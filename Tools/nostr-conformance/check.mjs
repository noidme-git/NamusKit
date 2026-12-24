// Checks NamusKitNostr's output with nostr-tools, an independent Nostr implementation, and writes nostr-tools' own
// output back for NamusKitNostr's tests to check.
//
//   node check.mjs <folder>
//
// <folder>/namuskit-nostr/ holds the fixtures NamusKitNostr's conformance tests wrote. This script verifies each with
// nostr-tools: event IDs and Schnorr signatures, NIP-19 forms, NIP-44 conversation keys and payloads in both length
// forms, NIP-59 gift wraps and their seals, the NIP-42 response to a challenge, filters, the messages a client and a
// relay send, and a count (NIP-45) both ways; and that each fixture holds the cases the check is about, so one cut
// short by mistake fails. Then it makes the same fixtures with nostr-tools, from the same parts and the same test
// keys, whose public keys and NIP-19 forms it derives itself, into <folder>/nostr-tools/, for the Swift tests to
// verify the other way. It exits with 1 if any check fails.
//
// The fixtures' shapes are described in Tests/NamusKitNostrTests/Atoms/Conformance.swift, and the count's in
// Conformance+Count.swift beside it. Every protocol value in them is the exact JSON text its implementation wrote, kept
// as a string.

import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { AbstractRelay } from 'nostr-tools/abstract-relay'
import { matchFilter } from 'nostr-tools/filter'
import {
  ClientAuth,
  GiftWrap,
  Seal,
  isAddressableKind,
  isEphemeralKind,
  isRegularKind,
  isReplaceableKind,
} from 'nostr-tools/kinds'
import * as nip17 from 'nostr-tools/nip17'
import * as nip19 from 'nostr-tools/nip19'
import { makeAuthEvent } from 'nostr-tools/nip42'
import * as nip44 from 'nostr-tools/nip44'
import * as nip59 from 'nostr-tools/nip59'
import { finalizeEvent, getEventHash, getPublicKey, validateEvent, verifyEvent } from 'nostr-tools/pure'
import { bytesToHex, hexToBytes, normalizeURL } from 'nostr-tools/utils'

const folder = process.argv[2]
if (!folder) {
  console.error('Usage: node check.mjs <folder>')
  process.exit(2)
}
const ours = join(folder, 'namuskit-nostr')
const theirs = join(folder, 'nostr-tools')
const version = JSON.parse(readFileSync(new URL('./node_modules/nostr-tools/package.json', import.meta.url))).version
const implementation = `nostr-tools ${version}`
const twoDays = 2 * 24 * 60 * 60
// The most bytes of text NIP-44's two-byte length carries; longer text takes the six-byte length.
const longestTwoByteLength = 65535

// MARK: Reporting

let checked = 0
const failures = []

/** Runs one check, and records its failure with `label` instead of stopping. */
async function check(label, body) {
  checked += 1
  try {
    await body()
  } catch (error) {
    failures.push(`${label}: ${error.message.split('\n')[0]}`)
  }
}

/** A check that `body` fails: the verifiers must refuse what was changed. */
async function checkRefused(label, body) {
  await check(label, async () => {
    let refused = false
    try {
      await body()
    } catch {
      refused = true
    }
    assert.ok(refused, 'a changed value was accepted')
  })
}

/** Checks that a fixture's list holds cases, each named once, so a list emptied by mistake fails here. */
async function checkCases(label, names) {
  await check(`${label}: cases`, () => {
    assert.ok(names.length > 0, 'no cases')
    assert.equal(new Set(names).size, names.length, 'a name used more than once')
  })
}

const read = (name) => JSON.parse(readFileSync(join(ours, name), 'utf8'))
const write = (name, fixture) => writeFileSync(join(theirs, name), JSON.stringify(fixture, null, 2) + '\n')

// MARK: Verifying, either side's fixtures

const secretKey = (keys, name) => hexToBytes(keys[name].secretKey)
const publicKey = (keys, name) => keys[name].publicKey
const conversationKey = (keys, privateName, publicName) =>
  nip44.v2.utils.getConversationKey(secretKey(keys, privateName), publicKey(keys, publicName))

/** Checks a signed event object: its seven fields, its ID, its signature, and its author when given. */
function verifyEventObject(event, author) {
  assert.deepEqual(Object.keys(event).sort(), ['content', 'created_at', 'id', 'kind', 'pubkey', 'sig', 'tags'])
  assert.ok(validateEvent(event), 'not an event')
  assert.match(event.id, /^[0-9a-f]{64}$/)
  assert.match(event.sig, /^[0-9a-f]{128}$/)
  assert.ok(Number.isSafeInteger(event.created_at) && event.created_at >= 0, 'created_at')
  assert.ok(Number.isSafeInteger(event.kind) && event.kind >= 0 && event.kind <= 65535, 'kind')
  assert.equal(getEventHash(event), event.id, 'the ID is not the hash of the serialization')
  assert.ok(verifyEvent({ ...event }), 'the signature does not verify')
  if (author !== undefined) assert.equal(event.pubkey, author, 'author')
  return event
}

/** Checks a signed event's JSON text. */
const verifyEventJSON = (json, author) => verifyEventObject(JSON.parse(json), author)

/** A copy of an object as JSON has it: without the symbols nostr-tools marks verified events with. */
const plain = (object) => JSON.parse(JSON.stringify(object))

/** Checks a rumor: an unsigned event with the ID of its serialization. */
function verifyRumor(json, author) {
  const rumor = JSON.parse(json)
  assert.deepEqual(Object.keys(rumor).sort(), ['content', 'created_at', 'id', 'kind', 'pubkey', 'tags'])
  assert.ok(validateEvent(rumor), 'not an event')
  assert.equal(getEventHash(rumor), rumor.id, 'the ID is not the hash of the serialization')
  assert.equal(rumor.pubkey, author, 'author')
  return rumor
}

/** Checks a filter object's fields against NIP-01, and NIP-50's search. */
function verifyFilterShape(filter) {
  const hex64 = (value) => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value)
  const count = (value) => Number.isSafeInteger(value) && value >= 0
  for (const [key, value] of Object.entries(filter)) {
    if (key === 'ids' || key === 'authors') assert.ok(Array.isArray(value) && value.every(hex64), key)
    else if (key === 'kinds') assert.ok(Array.isArray(value) && value.every(count), key)
    else if (/^#[a-zA-Z]$/.test(key)) assert.ok(Array.isArray(value) && value.every((v) => typeof v === 'string'), key)
    else if (key === 'since' || key === 'until' || key === 'limit') assert.ok(count(value), key)
    else if (key === 'search') assert.equal(typeof value, 'string', key)
    else assert.fail(`unexpected field ${key}`)
  }
}

async function verifyKeys(source, keys) {
  await checkCases(`${source} keys`, Object.keys(keys))
  for (const [name, key] of Object.entries(keys)) {
    await check(`${source} keys: ${name}`, () => {
      assert.equal(getPublicKey(hexToBytes(key.secretKey)), key.publicKey, 'public key')
      assert.equal(nip19.npubEncode(key.publicKey), key.npub, 'npub')
      assert.equal(nip19.nsecEncode(hexToBytes(key.secretKey)), key.nsec, 'nsec')
      assert.equal(bytesToHex(nip19.decode(key.nsec).data), key.secretKey, 'nsec decoded')
      assert.equal(nip19.decode(key.npub).data, key.publicKey, 'npub decoded')
    })
  }
}

async function verifyEvents(source, fixture) {
  await verifyKeys(source, fixture.keys)
  await checkCases(`${source} events`, fixture.events.map(({ name }) => name))
  await checkCases(`${source} rumors`, fixture.rumors.map(({ name }) => name))
  await check(`${source} events: every kind class`, () => {
    const kinds = fixture.events.map(({ json }) => JSON.parse(json).kind)
    for (const [kindClass, isOfClass] of Object.entries({
      regular: isRegularKind,
      replaceable: isReplaceableKind,
      ephemeral: isEphemeralKind,
      addressable: isAddressableKind,
    })) {
      assert.ok(kinds.some(isOfClass), `no ${kindClass} kind`)
    }
  })
  for (const entry of fixture.events) {
    await check(`${source} events: ${entry.name}`, () => {
      const event = verifyEventJSON(entry.json, publicKey(fixture.keys, entry.signer))
      assert.equal(nip19.noteEncode(event.id), entry.note, 'note')
      assert.equal(nip19.decode(entry.note).data, event.id, 'note decoded')
      assert.equal(isReplaceableKind(event.kind), entry.replaceable, 'replaceable')
      assert.equal(isEphemeralKind(event.kind), entry.ephemeral, 'ephemeral')
      assert.equal(isAddressableKind(event.kind), entry.addressable, 'addressable')
    })
  }
  for (const rumor of fixture.rumors) {
    await check(`${source} rumors: ${rumor.name}`, () => verifyRumor(rumor.json, publicKey(fixture.keys, rumor.author)))
  }
}

async function verifyNIP44(source, fixture) {
  await verifyKeys(source, fixture.keys)
  await checkCases(
    `${source} conversation keys`,
    fixture.conversationKeys.map(({ privateKey, publicKey }) => `${privateKey} with ${publicKey}`),
  )
  await checkCases(`${source} NIP-44`, fixture.payloads.map(({ name }) => name))
  await check(`${source} NIP-44: both ends of the two-byte length, and the six-byte length`, () => {
    const lengths = fixture.payloads.map(({ plaintext }) => new TextEncoder().encode(plaintext).length)
    assert.ok(lengths.includes(1), 'no one-byte text')
    assert.ok(lengths.includes(longestTwoByteLength), 'no text of the longest two-byte length')
    assert.ok(lengths.some((length) => length > longestTwoByteLength), 'no text of the six-byte length')
  })
  for (const agreement of fixture.conversationKeys) {
    await check(`${source} conversation keys: ${agreement.privateKey} with ${agreement.publicKey}`, () => {
      const key = conversationKey(fixture.keys, agreement.privateKey, agreement.publicKey)
      assert.equal(bytesToHex(key), agreement.conversationKey)
      const reversed = conversationKey(fixture.keys, agreement.publicKey, agreement.privateKey)
      assert.equal(bytesToHex(reversed), agreement.conversationKey, 'the other side agrees another key')
    })
  }
  for (const payload of fixture.payloads) {
    await check(`${source} NIP-44: ${payload.name}`, () => verifyPayload(fixture.keys, payload))
  }
}

/** Checks one NIP-44 payload: it opens to its text, and sealing the text with its nonce gives it again. */
function verifyPayload(keys, payload) {
  const opening = conversationKey(keys, payload.recipient, payload.sender)
  assert.equal(nip44.v2.decrypt(payload.payload, opening), payload.plaintext, 'opened to other text')
  const sealing = conversationKey(keys, payload.sender, payload.recipient)
  const sealed = nip44.v2.encrypt(payload.plaintext, sealing, hexToBytes(payload.nonce))
  assert.equal(sealed, payload.payload, 'sealing again with the nonce gives another payload')
}

async function verifyGiftWraps(source, fixture) {
  await verifyKeys(source, fixture.keys)
  await checkCases(`${source} gift wraps`, fixture.wraps.map(({ name }) => name))
  const sealLengths = []
  for (const entry of fixture.wraps) {
    await check(`${source} gift wraps: ${entry.name}`, () => sealLengths.push(verifyWrap(fixture, entry)))
  }
  await check(`${source} gift wraps: to another person, to the sender, and a seal of the six-byte length`, () => {
    assert.ok(fixture.wraps.some(({ sender, recipient }) => sender !== recipient), 'none to another person')
    assert.ok(fixture.wraps.some(({ sender, recipient }) => sender === recipient), 'none to the sender')
    assert.ok(sealLengths.some((length) => length > longestTwoByteLength), 'no seal of the six-byte length')
  })
}

/**
 * Checks one gift wrap, layer by layer, then unwraps it with nostr-tools' NIP-59 and NIP-17 code. Returns the length of
 * the seal's JSON, in bytes.
 */
function verifyWrap(fixture, entry) {
  const inWindow = (date) => date >= fixture.now - fixture.dateSpread && date <= fixture.now
  const recipientKey = secretKey(fixture.keys, entry.recipient)
  const sender = publicKey(fixture.keys, entry.sender)

  const wrap = verifyEventJSON(entry.wrap)
  assert.equal(wrap.kind, GiftWrap, 'wrap kind')
  assert.deepEqual(wrap.tags[0], ['p', publicKey(fixture.keys, entry.recipient)], 'the wrap names its recipient first')
  assert.notEqual(wrap.pubkey, sender, 'the wrap is signed by the sender')
  assert.ok(inWindow(wrap.created_at), 'wrap date')

  const sealKey = nip44.v2.utils.getConversationKey(recipientKey, wrap.pubkey)
  const sealJSON = nip44.v2.decrypt(wrap.content, sealKey)
  const seal = verifyEventObject(JSON.parse(sealJSON), sender)
  assert.equal(seal.kind, Seal, 'seal kind')
  assert.deepEqual(seal.tags, [], 'seal tags')
  assert.ok(inWindow(seal.created_at), 'seal date')

  const expected = verifyRumor(entry.rumor, sender)
  assert.deepEqual(nip59.unwrapEvent(JSON.parse(entry.wrap), recipientKey), expected, 'nip59 unwraps another rumor')
  assert.deepEqual(nip17.unwrapEvent(JSON.parse(entry.wrap), recipientKey), expected, 'nip17 unwraps another rumor')
  return new TextEncoder().encode(sealJSON).length
}

async function verifyFilters(source, fixture) {
  await verifyKeys(source, fixture.keys)
  await checkCases(`${source} filtered events`, fixture.events.map(({ name }) => name))
  await checkCases(`${source} filters`, fixture.filters.map(({ name }) => name))
  await check(`${source} filters: one matching every event, and one matching none`, () => {
    const matched = fixture.filters.map(({ matches }) => matches.length)
    assert.ok(matched.includes(fixture.events.length), 'none matches every event')
    assert.ok(matched.includes(0), 'none matches no event')
  })
  const events = fixture.events.map((entry) => ({ name: entry.name, event: verifyEventJSON(entry.json) }))
  for (const entry of fixture.filters) {
    await check(`${source} filters: ${entry.name}`, () => {
      const filter = JSON.parse(entry.json)
      verifyFilterShape(filter)
      const matches = events.filter(({ event }) => matchFilter(filter, event)).map(({ name }) => name)
      assert.deepEqual(matches, entry.matches)
    })
  }
}

async function verifyClientMessages(source, fixture) {
  await verifyKeys(source, fixture.keys)
  const filters = fixture.filters.map((json) => JSON.parse(json))
  await check(`${source} client messages: REQ`, () => {
    const [type, id, ...sent] = JSON.parse(fixture.request)
    assert.equal(type, 'REQ')
    assert.equal(id, fixture.subscriptionID)
    assert.deepEqual(sent, filters)
    sent.forEach(verifyFilterShape)
  })
  await check(`${source} client messages: CLOSE`, () => {
    assert.deepEqual(JSON.parse(fixture.close), ['CLOSE', fixture.subscriptionID])
  })
  await check(`${source} client messages: EVENT`, () => {
    const [type, event, ...rest] = JSON.parse(fixture.publish)
    assert.equal(type, 'EVENT')
    assert.deepEqual(rest, [])
    assert.deepEqual(verifyEventObject(event), JSON.parse(fixture.published))
  })
  await check(`${source} client messages: AUTH by every key`, () => {
    const signers = fixture.authentications.map(({ signer }) => signer).sort()
    assert.deepEqual(signers, Object.keys(fixture.keys).sort())
  })
  const template = makeAuthEvent(normalizeURL(fixture.relay), fixture.challenge)
  for (const authentication of fixture.authentications) {
    await check(`${source} client messages: AUTH by ${authentication.signer}`, () => {
      const [type, event, ...rest] = JSON.parse(authentication.text)
      assert.equal(type, 'AUTH')
      assert.deepEqual(rest, [])
      verifyEventObject(event, publicKey(fixture.keys, authentication.signer))
      // As a relay checks a response (NIP-42): its kind, the challenge it sent, its own URL, and a recent date.
      assert.equal(event.kind, ClientAuth)
      assert.deepEqual(event.tags.map(([name]) => name), template.tags.map(([name]) => name), 'tag names')
      const tag = (name) => event.tags.find(([tagName]) => tagName === name)?.[1]
      assert.equal(tag('challenge'), fixture.challenge, 'challenge')
      assert.equal(normalizeURL(tag('relay')), normalizeURL(fixture.relay), 'relay')
      assert.equal(event.content, template.content, 'content')
      assert.ok(Math.abs(event.created_at - fixture.now) <= 600, 'not within ten minutes')
    })
  }
}

/** A socket that records what nostr-tools' relay sends, and delivers what the test plays as the relay. */
function scriptedSockets() {
  const sockets = []
  class ScriptedSocket {
    static CONNECTING = 0
    static OPEN = 1
    static CLOSING = 2
    static CLOSED = 3
    constructor(url) {
      this.url = url
      this.readyState = ScriptedSocket.CONNECTING
      this.sent = []
      sockets.push(this)
      setImmediate(() => {
        this.readyState = ScriptedSocket.OPEN
        this.onopen?.()
      })
    }

    send(text) {
      this.sent.push(text)
    }

    close() {
      this.readyState = ScriptedSocket.CLOSED
    }

    deliver(text) {
      this.onmessage?.({ data: text })
    }
  }
  return { sockets, ScriptedSocket }
}

/** Lets nostr-tools' relay finish what it started: its sends wait for a promise. */
const settle = () => new Promise((resolve) => setImmediate(resolve))

/** nostr-tools' relay on a scripted socket, connected. */
async function connectedRelay(url) {
  const { sockets, ScriptedSocket } = scriptedSockets()
  const relay = new AbstractRelay(url, { verifyEvent, websocketImplementation: ScriptedSocket })
  await relay.connect()
  return { relay, socket: sockets[0] }
}

/** Plays NamusKitNostr's relay messages to nostr-tools' client, and checks what it makes of each. */
async function verifyRelayMessages(source, fixture) {
  await verifyKeys(source, fixture.keys)
  const { relay, socket } = await connectedRelay('wss://relay.example.com')
  const received = []
  const invalid = []
  const closings = []
  const notices = []
  let ended = 0
  relay.onnotice = (message) => notices.push(message)
  relay.subscribe(fixture.filters.map((json) => JSON.parse(json)), {
    id: fixture.subscriptionID,
    onevent: (event) => received.push(event),
    oninvalidevent: (event) => invalid.push(event),
    oneose: () => (ended += 1),
    onclose: (reason) => closings.push(reason),
  })
  await settle()

  await check(`${source} relay messages: EVENT`, () => {
    socket.deliver(fixture.messages.event)
    assert.deepEqual(invalid, [], 'nostr-tools found the event invalid')
    assert.equal(received.length, 1, 'nostr-tools delivered no event')
    assert.deepEqual(plain(received[0]), JSON.parse(fixture.event))
  })
  await check(`${source} relay messages: EOSE`, () => {
    socket.deliver(fixture.messages.endOfStoredEvents)
    assert.equal(ended, 1)
  })
  const accepted = relay.publish(JSON.parse(fixture.accepted))
  const refused = relay.publish(JSON.parse(fixture.refused))
  // Handled here too, so a publication that times out fails its check instead of ending the run.
  accepted.catch(() => {})
  refused.catch(() => {})
  await settle()
  await check(`${source} relay messages: OK, accepted`, async () => {
    socket.deliver(fixture.messages.accepted)
    assert.equal(await accepted, '')
  })
  await check(`${source} relay messages: OK, refused`, async () => {
    socket.deliver(fixture.messages.refused)
    await assert.rejects(refused, { message: fixture.refusal })
  })
  await check(`${source} relay messages: NOTICE`, () => {
    socket.deliver(fixture.messages.notice)
    assert.deepEqual(notices, [fixture.notice])
  })
  await check(`${source} relay messages: AUTH`, () => {
    socket.deliver(fixture.messages.challenge)
    assert.equal(relay.challenge, fixture.challenge)
  })
  await check(`${source} relay messages: CLOSED`, () => {
    socket.deliver(fixture.messages.closed)
    assert.deepEqual(closings, [fixture.closing])
  })
  relay.close()
}

/** Checks a count (NIP-45): the `COUNT` a client sends, with the fixture's filters. */
async function verifyCountMessages(source, fixture) {
  await verifyKeys(source, fixture.keys)
  await check(`${source} count messages: COUNT`, () => {
    const [type, id, ...sent] = JSON.parse(fixture.request)
    assert.equal(type, 'COUNT')
    assert.equal(id, fixture.subscriptionID)
    assert.deepEqual(sent, fixture.filters.map((json) => JSON.parse(json)))
    sent.forEach(verifyFilterShape)
  })
}

/**
 * Plays NamusKitNostr's answers to a count to nostr-tools' client, which asks with the fixture's filters: its `COUNT`
 * must be the one NamusKitNostr wrote, and it must read each answer's count, and whether that's an estimate.
 */
async function verifyCountAnswers(source, fixture) {
  await checkCases(`${source} count answers`, fixture.answers.map(({ name }) => name))
  await check(`${source} count answers: an exact count and an estimate`, () => {
    assert.ok(fixture.answers.some(({ approximate }) => approximate), 'no estimate')
    assert.ok(fixture.answers.some(({ approximate }) => !approximate), 'no exact count')
  })
  const { relay, socket } = await connectedRelay('wss://relay.example.com')
  const filters = fixture.filters.map((json) => JSON.parse(json))
  for (const answer of fixture.answers) {
    await check(`${source} count answers: ${answer.name}`, async () => {
      let payload
      const counting = relay.countWithHLL(filters, { id: fixture.subscriptionID }).then((read) => (payload = read))
      // Handled here too, so a count no answer ends fails its check, and closing the relay doesn't end the run.
      counting.catch(() => {})
      await settle()
      const request = socket.sent.at(-1)
      socket.deliver(answer.text)
      await settle()
      assert.deepEqual(JSON.parse(request), JSON.parse(fixture.request), 'COUNT')
      assert.ok(payload, 'nostr-tools read no count')
      assert.equal(payload.count, answer.count, 'count')
      assert.equal(payload.approximate === true, answer.approximate, 'approximate')
    })
  }
  relay.close()
}

// MARK: Making nostr-tools' fixtures, from the same parts

/** The fixtures' keys as nostr-tools derives them from each secret: the public key, and both NIP-19 forms. */
function keysFrom(source) {
  return Object.fromEntries(
    Object.entries(source.keys).map(([name, { secretKey: secret }]) => {
      const publicKey = getPublicKey(hexToBytes(secret))
      const nsec = nip19.nsecEncode(hexToBytes(secret))
      return [name, { secretKey: secret, publicKey, nsec, npub: nip19.npubEncode(publicKey) }]
    }),
  )
}

/** The parts of an event its author signs, but its author. */
const templateOf = ({ kind, tags, content, created_at }) => ({ kind, tags, content, created_at })

function makeEvents(source) {
  const keys = keysFrom(source)
  const events = source.events.map((entry) => {
    const event = finalizeEvent(templateOf(JSON.parse(entry.json)), secretKey(keys, entry.signer))
    return {
      name: entry.name,
      signer: entry.signer,
      json: JSON.stringify(event),
      note: nip19.noteEncode(event.id),
      replaceable: isReplaceableKind(event.kind),
      ephemeral: isEphemeralKind(event.kind),
      addressable: isAddressableKind(event.kind),
    }
  })
  const rumors = source.rumors.map((entry) => {
    const rumor = nip59.createRumor(templateOf(JSON.parse(entry.json)), secretKey(keys, entry.author))
    return { name: entry.name, author: entry.author, json: JSON.stringify(rumor) }
  })
  return { implementation, keys, events, rumors }
}

function makeNIP44(source) {
  const keys = keysFrom(source)
  const conversationKeys = source.conversationKeys.map(({ privateKey, publicKey: other }) => ({
    privateKey,
    publicKey: other,
    conversationKey: bytesToHex(conversationKey(keys, privateKey, other)),
  }))
  const payloads = source.payloads.map(({ name, sender, recipient, plaintext }) => {
    const nonce = new Uint8Array(randomBytes(32))
    const payload = nip44.v2.encrypt(plaintext, conversationKey(keys, sender, recipient), nonce)
    return { name, sender, recipient, plaintext, nonce: bytesToHex(nonce), payload }
  })
  return { implementation, keys, conversationKeys, payloads }
}

function makeGiftWraps(source) {
  const keys = keysFrom(source)
  const started = Math.floor(Date.now() / 1000)
  const wraps = source.wraps.map((entry) => {
    const rumor = nip59.createRumor(templateOf(JSON.parse(entry.rumor)), secretKey(keys, entry.sender))
    const seal = nip59.createSeal(rumor, secretKey(keys, entry.sender), publicKey(keys, entry.recipient))
    const wrap = nip59.createWrap(seal, publicKey(keys, entry.recipient))
    const { name, sender, recipient } = entry
    return { name, sender, recipient, wrap: JSON.stringify(wrap), rumor: JSON.stringify(rumor) }
  })
  // NIP-17's own helper, which makes the rumor itself.
  const direct = nip17.wrapEvent(secretKey(keys, 'alice'), { publicKey: publicKey(keys, 'bob') }, 'Sent by nostr-tools')
  const rumor = nip17.unwrapEvent(direct, secretKey(keys, 'bob'))
  const wrap = JSON.stringify(direct)
  wraps.push({ name: 'nip17 direct message', sender: 'alice', recipient: 'bob', wrap, rumor: JSON.stringify(rumor) })
  // nostr-tools rounds its dates to the nearest second, so one can be a second past the last whole second.
  const now = Math.ceil(Date.now() / 1000)
  return { implementation, keys, now, dateSpread: twoDays + (now - started), wraps }
}

function makeFilters(source) {
  const keys = keysFrom(source)
  const events = source.events.map((entry) => {
    const event = finalizeEvent(templateOf(JSON.parse(entry.json)), secretKey(keys, signerOf(keys, entry.json)))
    return { name: entry.name, event }
  })
  const filters = source.filters.map((entry) => {
    const filter = JSON.parse(entry.json)
    const matches = events.filter(({ event }) => matchFilter(filter, event)).map(({ name }) => name)
    return { name: entry.name, json: JSON.stringify(filter), matches }
  })
  const named = events.map(({ name, event }) => ({ name, json: JSON.stringify(event) }))
  return { implementation, keys, events: named, filters }
}

/** The name of the key that signed an event's JSON. */
function signerOf(keys, json) {
  const author = JSON.parse(json).pubkey
  const name = Object.keys(keys).find((key) => keys[key].publicKey === author)
  assert.ok(name, 'signed by a key the fixture does not hold')
  return name
}

async function makeClientMessages(source) {
  const keys = keysFrom(source)
  const { relay, socket } = await connectedRelay(source.relay)
  const filters = source.filters.map((json) => JSON.parse(json))

  const subscription = relay.subscribe(filters, { id: source.subscriptionID, onevent() {} })
  await settle()
  const request = socket.sent.at(-1)
  socket.deliver(JSON.stringify(['EOSE', source.subscriptionID]))
  subscription.close()
  await settle()
  const close = socket.sent.at(-1)

  const now = Math.floor(Date.now() / 1000)
  const event = finalizeEvent({ kind: 1, tags: [], content: 'Hello', created_at: now }, secretKey(keys, 'alice'))
  const publishing = relay.publish(event)
  await settle()
  const publish = socket.sent.at(-1)
  socket.deliver(JSON.stringify(['OK', event.id, true, '']))
  await publishing
  relay.close()

  // nostr-tools answers one challenge per connection, so each key gets a connection of its own.
  const authentications = []
  for (const signer of Object.keys(keys).sort()) {
    const session = await connectedRelay(source.relay)
    session.socket.deliver(JSON.stringify(['AUTH', source.challenge]))
    const answering = session.relay.auth((template) => finalizeEvent(template, secretKey(keys, signer)))
    await settle()
    const text = session.socket.sent.at(-1)
    session.socket.deliver(JSON.stringify(['OK', JSON.parse(text)[1].id, true, '']))
    await answering
    session.relay.close()
    authentications.push({ signer, text })
  }

  return {
    implementation,
    keys,
    relay: relay.url,
    now,
    challenge: source.challenge,
    subscriptionID: source.subscriptionID,
    filters: filters.map((filter) => JSON.stringify(filter)),
    published: JSON.stringify(event),
    request,
    close,
    publish,
    authentications,
  }
}

/** nostr-tools' `COUNT` for the same filters. A client, it writes no answers. */
async function makeCountMessages(source) {
  const { relay, socket } = await connectedRelay('wss://relay.example.com')
  const filters = source.filters.map((json) => JSON.parse(json))
  const counting = relay.count(filters, { id: source.subscriptionID })
  await settle()
  const request = socket.sent.at(-1)
  socket.deliver(JSON.stringify(['COUNT', source.subscriptionID, { count: 0 }]))
  await counting
  relay.close()
  return {
    implementation,
    keys: keysFrom(source),
    subscriptionID: source.subscriptionID,
    filters: filters.map((filter) => JSON.stringify(filter)),
    request,
    answers: [],
  }
}

// MARK: Changed values the verifiers must refuse

const changedContent = (json) => JSON.stringify({ ...JSON.parse(json), content: JSON.parse(json).content + '!' })

async function checkTheCheckerRefusesChanges(events, payloads, wraps) {
  const [event, payload, wrap] = [events.events[1], payloads.payloads[0], wraps.wraps[0]]
  if (!event || !payload || !wrap) {
    // Changing a value that isn't there would throw, and pass as refused.
    await check('changed values are refused', () => assert.fail('no event, payload or gift wrap to change'))
    return
  }
  await checkRefused('a changed event is refused', () => verifyEventJSON(changedContent(event.json)))

  const flipped = payload.payload.slice(0, 50) + (payload.payload[50] === 'A' ? 'B' : 'A') + payload.payload.slice(51)
  const changedPayload = { ...payload, payload: flipped }
  await checkRefused('a changed NIP-44 payload is refused', () => verifyPayload(payloads.keys, changedPayload))
  const otherText = { ...payload, plaintext: payload.plaintext + '!' }
  await checkRefused('a payload checked against other text is refused', () => verifyPayload(payloads.keys, otherText))

  const changedWrap = { ...wrap, wrap: changedContent(wrap.wrap) }
  await checkRefused('a changed gift wrap is refused', () => verifyWrap(wraps, changedWrap))
  const otherRumor = { ...wrap, rumor: changedContent(wrap.rumor) }
  await checkRefused('a gift wrap checked against another rumor is refused', () => verifyWrap(wraps, otherRumor))
}

// MARK: The run

const swift = {
  events: read('events.json'),
  nip44: read('nip44.json'),
  giftWraps: read('gift-wraps.json'),
  filters: read('filters.json'),
  clientMessages: read('client-messages.json'),
  relayMessages: read('relay-messages.json'),
  countMessages: read('count-messages.json'),
}
const source = 'NamusKitNostr'
await verifyEvents(source, swift.events)
await verifyNIP44(source, swift.nip44)
await verifyGiftWraps(source, swift.giftWraps)
await verifyFilters(source, swift.filters)
await verifyClientMessages(source, swift.clientMessages)
await verifyRelayMessages(source, swift.relayMessages)
await verifyCountMessages(source, swift.countMessages)
await verifyCountAnswers(source, swift.countMessages)
await checkTheCheckerRefusesChanges(swift.events, swift.nip44, swift.giftWraps)

const made = {
  events: makeEvents(swift.events),
  nip44: makeNIP44(swift.nip44),
  giftWraps: makeGiftWraps(swift.giftWraps),
  filters: makeFilters(swift.filters),
  clientMessages: await makeClientMessages(swift.clientMessages),
  countMessages: await makeCountMessages(swift.countMessages),
}
// nostr-tools' own output passes the same checks, or the checks themselves are wrong.
const self = implementation
await verifyEvents(self, made.events)
await verifyNIP44(self, made.nip44)
await verifyGiftWraps(self, made.giftWraps)
await verifyFilters(self, made.filters)
await verifyClientMessages(self, made.clientMessages)
await verifyCountMessages(self, made.countMessages)

mkdirSync(theirs, { recursive: true })
write('events.json', made.events)
write('nip44.json', made.nip44)
write('gift-wraps.json', made.giftWraps)
write('filters.json', made.filters)
write('client-messages.json', made.clientMessages)
write('count-messages.json', made.countMessages)

if (failures.length > 0) {
  console.error(`${failures.length} of ${checked} checks failed:`)
  for (const failure of failures) console.error(`  ✗ ${failure}`)
  process.exit(1)
}
console.log(`All ${checked} checks passed with ${implementation}. Its fixtures are in ${theirs}.`)

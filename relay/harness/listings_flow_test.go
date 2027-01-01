package harness

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"image"
	"image/color"
	"image/jpeg"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
)

// A listing's life, end to end: each flow drives a relay that runs the public-listings template through relay-policy,
// and the commands beside it, as an operator runs them. A flow takes what starts its relay, so the same flow runs here
// on the fake (StartFake), in every run, and on strfry itself in the tests behind the harness build tag
// (listings_e2e_test.go).

func TestAListingPostedIsFoundOnTheFake(t *testing.T) { aListingPostedIsFound(t, StartFake) }

func TestAPhotoIsTakenFromAKnownKeyWithoutExifOnTheFake(t *testing.T) {
	aPhotoIsTakenFromAKnownKeyWithoutExif(t, StartFake)
}

func TestAHeldListingIsFoundOnceApprovedOnTheFake(t *testing.T) {
	aHeldListingIsFoundOnceApproved(t, StartFake)
}

// relayStarter starts a flow's relay: Start, or StartFake.
type relayStarter func(t testing.TB, o Options) *Relay

// aListingPostedIsFound: on a relay that holds no new key's listings, a seller's listing the template takes is
// accepted, and a search finds it, as it was signed, by a word of its title and its category; the template refuses one
// with a phone number, which no search finds.
func aListingPostedIsFound(t *testing.T, start relayStarter) {
	relay := start(t, marketOptions(t, "hold"))
	search := startSearch(t, relay)
	seller := nostrtest.NewSigner("market-seller")
	saw := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw, barely used.")
	withNumber := signedListing(t, seller, "saw-2", "Bow saw", "Call 98765 43210 after six.")

	if answer := relay.Publish(t, withNumber); answer.Accepted ||
		answer.Text != "invalid: contact details aren't allowed [content.contact@content]" {
		t.Errorf("a listing with a phone number: %+v, want the template's refusal", answer)
	}
	if answer := relay.Publish(t, saw); !answer.Accepted {
		t.Fatalf("a listing the template takes: %+v, want it accepted", answer)
	}
	found := awaitFound(t, search, "saw")
	if len(found) != 1 || !reflect.DeepEqual(found[0], saw) {
		t.Errorf("the search finds %+v, want the listing alone, as it was signed", found)
	}
}

// aPhotoIsTakenFromAKnownKeyWithoutExif: the blob server, on its public-images template, takes a photo on a kind 24242
// authorization from a key its relay took an event by, serves it, and gives it a URL the listings' template takes in a
// listing; it refuses the same key's photo that carries Exif, and keeps none of it; and it refuses a key the relay
// never saw.
func aPhotoIsTakenFromAKnownKeyWithoutExif(t *testing.T, start relayStarter) {
	relay := start(t, marketOptions(t, "hold"))
	seller, stranger := nostrtest.NewSigner("market-seller"), nostrtest.NewSigner("market-stranger")
	profile := signedBy(t, seller, 0, `{"name":"Asha"}`)
	if answer := relay.Publish(t, profile); !answer.Accepted {
		t.Fatalf("a seller's profile: %+v, want it accepted", answer)
	}
	blobs := startBlobServer(t, relay)

	photo := jpegPhoto(t, 1)
	link := blobs.take(t, seller, photo)
	if served := blobs.get(t, photo); served.status != http.StatusOK || !bytes.Equal(served.body, photo) {
		t.Errorf("the photo is served with %d and %d bytes, want 200 and its %d", served.status, len(served.body),
			len(photo))
	}
	saw := signedListing(t, seller, "saw-1", "Hand saw", "A sharp saw.", []string{"image", link})
	if answer := relay.Publish(t, saw); !answer.Accepted {
		t.Errorf("a listing with the photo at %s: %+v, want it accepted", link, answer)
	}

	located := withExif(jpegPhoto(t, 2))
	if refused := blobs.upload(t, seller, located); refused.status < 400 || refused.status >= 500 ||
		!strings.Contains(refused.reason, "[blob.metadata") {
		t.Errorf("a photo with Exif: %d (%s), want it refused for its metadata", refused.status, refused.reason)
	}
	if served := blobs.get(t, located); served.status != http.StatusNotFound {
		t.Errorf("the photo with Exif is served with %d, want 404", served.status)
	}
	if refused := blobs.upload(t, stranger, jpegPhoto(t, 3)); refused.status != http.StatusForbidden {
		t.Errorf("a stranger's photo: %d (%s), want 403", refused.status, refused.reason)
	}
}

// aHeldListingIsFoundOnceApproved: a new key's first listing is held for review, by the template as it ships, and a
// resend is told the same; neither the relay nor a search serves it. Once it's approved in the write policy's hold
// store, strfry import puts it in the relay from the bytes the store kept, as the executor runs it; the relay serves it
// as its seller signed it, a search finds it, and a resend is answered as a duplicate.
//
// The hold store is the write policy's alone while the relay runs, and no command reaches it there yet, so the flow
// approves the listing in the store itself, while the relay is stopped, where a moderator's modctl will.
func aHeldListingIsFoundOnceApproved(t *testing.T, start relayStarter) {
	const held = "restricted: held for review [hold.new-key]"
	relay := start(t, marketOptions(t))
	search := startSearch(t, relay)
	saw := signedListing(t, nostrtest.NewSigner("market-new-seller"), "saw-1", "Hand saw", "A sharp saw, barely used.")

	for _, sending := range []string{"a new key's first listing", "the held listing sent again"} {
		if answer := relay.Publish(t, saw); answer.Accepted || answer.Text != held {
			t.Fatalf("%s: %+v, want %q", sending, answer, held)
		}
	}
	if served := relay.Read(t, nostr.Filter{IDs: []string{saw.ID}}).Events; len(served) != 0 {
		t.Errorf("the relay serves a held listing: %+v", served)
	}
	if found := finds(t, search, "saw"); len(found) != 0 {
		t.Errorf("a search finds a held listing: %+v", found)
	}

	var approved facts.HeldEvent
	relay.WhileStopped(t, func() {
		store, err := facts.Open(facts.Options{Dir: relay.Facts()})
		if err != nil {
			t.Fatal(err)
		}
		defer store.Close()
		if approved, err = store.Approve(saw.ID); err != nil {
			t.Fatal(err)
		}
	})
	strfry, err := executor.NewStrfry(relay.Command(t), executor.StrfryOptions{})
	if err != nil {
		t.Fatal(err)
	}
	if err := strfry.Import(t.Context(), approved.Raw); err != nil {
		t.Fatal(err)
	}
	if served := relay.Read(t, nostr.Filter{IDs: []string{saw.ID}}).Events; len(served) != 1 ||
		!reflect.DeepEqual(served[0], saw) {
		t.Errorf("the relay serves %+v, want the approved listing as its seller signed it", served)
	}
	if found := awaitFound(t, search, "saw"); len(found) != 1 || !reflect.DeepEqual(found[0], saw) {
		t.Errorf("the search finds %+v, want the approved listing alone, as it was signed", found)
	}
	if answer := relay.Publish(t, saw); !answer.Accepted || answer.Text != "duplicate: have this event" {
		t.Errorf("the approved listing sent again: %+v, want a duplicate", answer)
	}
}

// The templates the kit gives, from the package's folder, where its tests run.
const (
	policyTemplates = "../templates/policy"
	searchTemplate  = "../templates/search/listings.json"
	imagesTemplate  = "../templates/blob/public-images.json"
)

// marketCatalogue is the flows' catalogue in force, which the write policy and the search relay both read.
const marketCatalogue = `{"v":1,"version":1,"namespace":"shop","categories":[{"id":"tools"},
	{"id":"saws","parent":"tools","price":"required"}]}`

// photoHost is the host the public-listings template takes photos on, as the flows' blob server answers.
const photoHost = "blobs.example.org"

// marketOptions are a relay's that runs the public-listings template, with its lists and the flows' catalogue, as it
// ships but for the rules named, which the relay leaves out.
func marketOptions(t *testing.T, without ...string) Options {
	t.Helper()
	o := Options{Files: map[string][]byte{"catalogue.json": []byte(marketCatalogue)}, Catalogue: "catalogue.json"}
	for _, list := range []string{"lists/moderators", "lists/operators", "lists/screen.json"} {
		o.Files[list] = readPath(t, filepath.Join(policyTemplates, list))
	}
	o.Profile = edited(t, filepath.Join(policyTemplates, "public-listings.json"), func(profile map[string]any) {
		rules := profile["rules"].([]any)
		kept := slices.DeleteFunc(slices.Clone(rules), func(rule any) bool {
			name, _ := rule.(map[string]any)["rule"].(string)
			return slices.Contains(without, name)
		})
		if len(rules)-len(kept) != len(without) {
			t.Fatalf("the template doesn't have each rule of %q once", without)
		}
		profile["rules"] = kept
	})
	return o
}

// edited is the JSON object in the file at path, as edit leaves it.
func edited(t *testing.T, path string, edit func(object map[string]any)) []byte {
	t.Helper()
	return editedJSON(t, readPath(t, path), edit)
}

// editedJSON is the JSON object data holds, as edit leaves it.
func editedJSON(t *testing.T, data []byte, edit func(object map[string]any)) []byte {
	t.Helper()
	var object map[string]any
	if err := json.Unmarshal(data, &object); err != nil {
		t.Fatal(err)
	}
	edit(object)
	return asJSON(t, object)
}

// asJSON is value as JSON.
func asJSON(t *testing.T, value any) []byte {
	t.Helper()
	data, err := json.Marshal(value)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// readPath reads the file at path.
func readPath(t *testing.T, path string) []byte {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// signedBy is an event of the kind given, made now and signed by signer.
func signedBy(t *testing.T, signer nostrtest.Signer, kind nostr.Kind, content string, tags ...[]string) nostr.Event {
	t.Helper()
	event, err := signer.Sign(t.Context(), nostr.Event{CreatedAt: time.Now().Unix(), Kind: kind, Tags: tags,
		Content: content})
	if err != nil {
		t.Fatal(err)
	}
	return event
}

// signedListing is a listing of a saw at the d identifier, made now and signed by seller, that every rule of the
// public-listings template takes but for what its title, its description and more tags break.
func signedListing(t *testing.T, seller nostrtest.Signer, identifier, title, description string,
	more ...[]string) nostr.Event {
	t.Helper()
	now := time.Now()
	tags := [][]string{{"d", identifier}, {"title", title}, {"published_at", strconv.FormatInt(now.Unix(), 10)},
		{"expiration", strconv.FormatInt(now.Add(14*24*time.Hour).Unix(), 10)}, {"g", "u4p"}, {"g", "u4pr"},
		{"g", "u4pru"}, {"g", "u4pruy"}, {"t", "saws"}, {"t", "tools"}, {"price", "100", "XTS"}}
	return signedBy(t, seller, 30402, description, append(tags, more...)...)
}

// searchRelay is a search relay running beside a relay, as a client searches it, and the path of its control socket.
type searchRelay struct {
	*Relay
	control string
}

// startSearch runs search-relay beside relay, on the kit's template, until the test ends, and gives it as a relay a
// client searches.
func startSearch(t *testing.T, relay *Relay) searchRelay {
	t.Helper()
	at, err := url.Parse(relay.URL())
	if err != nil {
		t.Fatal(err)
	}
	relayPort, err := strconv.Atoi(at.Port())
	if err != nil {
		t.Fatal(err)
	}
	port, folder := testPort(t), socketFolder(t)
	files := map[string][]byte{
		"search.json": readPath(t, searchTemplate), "catalogue.json": []byte(marketCatalogue),
		"instance.json": asJSON(t, map[string]any{"v": 1, "name": instanceName, "hostnames": []string{"relay.example.com"},
			"host": map[string]string{"provider": "harness", "region": "local", "size": "test"},
			"modules": []map[string]any{{"module": "relay", "data": relayData, "port": relayPort},
				{"module": "search", "data": "/var/lib/harness/search", "port": port, "profile": "search.json",
					"clientAddressHeader": "x-client-address"}}}),
	}
	for name, data := range files {
		if err := writeFile(filepath.Join(folder, name), data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	control := filepath.Join(folder, "control.sock")
	runBeside(t, onPort(port), built(t, "search-relay"), "-instance", filepath.Join(folder, "instance.json"),
		"-control", control, "-bans", relay.BanList(),
		"-relay-max-message", strconv.Itoa(maxMessage), "-client-address-header", "x-client-address",
		"-scan", string(asJSON(t, append(relay.Command(t), "scan"))))
	return searchRelay{Relay: &Relay{url: "ws://[::1]:" + strconv.Itoa(port)}, control: control}
}

// finds are the saws a search for words finds now.
func finds(t *testing.T, search searchRelay, words string) []nostr.Event {
	t.Helper()
	answer := search.Read(t, nostr.Filter{Search: &words, Tags: map[string][]string{"t": {"saws"}}})
	if answer.Refusal != "" {
		t.Fatalf("the search relay refused a search: %q", answer.Refusal)
	}
	return answer.Events
}

// awaitFound is what a search for words finds once it finds anything, as the search relay follows its relay; or
// nothing, when it found nothing for answerWithin.
func awaitFound(t *testing.T, search searchRelay, words string) []nostr.Event {
	t.Helper()
	// A search every half second stays within the template's read budget, 60 in 20 seconds for each network.
	for began := time.Now(); time.Since(began) < answerWithin; time.Sleep(2 * retryAfter) {
		if found := finds(t, search, words); len(found) > 0 {
			return found
		}
	}
	return nil
}

// blobServer is a blob server running beside a relay: its port, and the path of its control socket.
type blobServer struct {
	port    int
	control string
}

// startBlobServer runs blob-server beside relay until the test ends, on the kit's public-images template, but that it
// serves a photo unchecked: the command takes no classifier yet, and the template as it ships needs one.
func startBlobServer(t *testing.T, relay *Relay) blobServer {
	t.Helper()
	port, folder := testPort(t), socketFolder(t)
	control := filepath.Join(folder, "control.sock")
	profile := edited(t, imagesTemplate, func(profile map[string]any) {
		profile["safety"].(map[string]any)["servePending"] = true
	})
	config := asJSON(t, map[string]any{"v": 1, "listen": net.JoinHostPort("::1", strconv.Itoa(port)),
		"namespaces": []map[string]any{{"name": "photos", "hosts": []string{photoHost},
			"store": filepath.Join(folder, "photos"), "profile": "photos.json", "bans": relay.BanList(),
			"drafts": filepath.Join(folder, "drafts"), "control": control,
			"relay": map[string]any{"url": relay.URL(), "maxMessage": maxMessage,
				"scan": append(relay.Command(t), "scan")}}}})
	for name, data := range map[string][]byte{"photos.json": profile, "config.json": config} {
		if err := writeFile(filepath.Join(folder, name), data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	runBeside(t, onPort(port), built(t, "blob-server"), "-config", filepath.Join(folder, "config.json"))
	return blobServer{port: port, control: control}
}

// blobAnswer is the blob server's answer to one request.
type blobAnswer struct {
	status int
	reason string // its X-Reason
	body   []byte
}

// upload sends photo to the server, as a Blossom client does (BUD-02, BUD-11), authorized by signer for its hash.
func (b blobServer) upload(t *testing.T, signer nostrtest.Signer, photo []byte) blobAnswer {
	t.Helper()
	return b.do(t, http.MethodPut, "/upload", photo, http.Header{
		"Authorization": {authorized(t, signer, blobauth.VerbUpload, []string{"x", hashOf(photo)})},
		"Content-Type":  {"image/jpeg"}, "X-Sha-256": {hashOf(photo)}})
}

// owned is how many photos the server holds of signer's, as it lists them to their owner (BUD-12).
func (b blobServer) owned(t *testing.T, signer nostrtest.Signer) int {
	t.Helper()
	answer := b.do(t, http.MethodGet, "/list/"+signer.PublicKey(), nil,
		http.Header{"Authorization": {authorized(t, signer, blobauth.VerbList)}})
	var listed []json.RawMessage
	if err := json.Unmarshal(answer.body, &listed); answer.status != http.StatusOK || err != nil {
		t.Fatalf("a key's list of its photos: %d (%s): %v", answer.status, answer.reason, err)
	}
	return len(listed)
}

// authorized is the Authorization header of a request for verb by signer (BUD-11), with the tags given.
func authorized(t *testing.T, signer nostrtest.Signer, verb blobauth.Verb, tags ...[]string) string {
	t.Helper()
	event := signedBy(t, signer, blobauth.Kind, "A request of the flow's", append(tags, []string{"t", string(verb)},
		[]string{"expiration", strconv.FormatInt(time.Now().Add(5*time.Minute).Unix(), 10)})...)
	return "Nostr " + base64.StdEncoding.EncodeToString(asJSON(t, event))
}

// take uploads photo as upload does, and gives its URL. It tries again while the server hasn't read its relay's events
// yet, so it can't say whom the relay knows, and fails the test when the server doesn't take the photo.
func (b blobServer) take(t *testing.T, signer nostrtest.Signer, photo []byte) string {
	t.Helper()
	taken := b.upload(t, signer, photo)
	for began := time.Now(); taken.status == http.StatusServiceUnavailable && time.Since(began) < answerWithin; {
		time.Sleep(retryAfter)
		taken = b.upload(t, signer, photo)
	}
	if taken.status != http.StatusCreated {
		t.Fatalf("a known key's photo: %d (%s), want 201", taken.status, taken.reason)
	}
	var descriptor struct{ URL string }
	if err := json.Unmarshal(taken.body, &descriptor); err != nil {
		t.Fatal(err)
	}
	return descriptor.URL
}

// get asks the server for photo by its hash.
func (b blobServer) get(t *testing.T, photo []byte) blobAnswer {
	t.Helper()
	return b.do(t, http.MethodGet, "/"+hashOf(photo)+".jpg", nil, http.Header{})
}

// do sends the server one request, for its photos' host.
func (b blobServer) do(t *testing.T, method, path string, body []byte, header http.Header) blobAnswer {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), answerWithin)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, method, "http://[::1]:"+strconv.Itoa(b.port)+path,
		bytes.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	request.Host, request.Header = photoHost, header
	client := http.Client{Transport: &http.Transport{DisableKeepAlives: true}}
	answer, err := client.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	read, err := io.ReadAll(answer.Body)
	if err != nil {
		t.Fatal(err)
	}
	return blobAnswer{status: answer.StatusCode, reason: answer.Header.Get("X-Reason"), body: read}
}

// hashOf is data's SHA-256, as 64 lowercase hex digits.
func hashOf(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// jpegPhoto is a small JPEG, another for each shade, as an encoder writes one: no metadata.
func jpegPhoto(t *testing.T, shade byte) []byte {
	t.Helper()
	picture := image.NewGray(image.Rect(0, 0, 16, 12))
	for x := range 16 {
		picture.SetGray(x, 0, color.Gray{Y: byte(x) * 16})
		picture.SetGray(x, 6, color.Gray{Y: shade * 60})
	}
	var out bytes.Buffer
	if err := jpeg.Encode(&out, picture, nil); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// withExif is photo, a JPEG, with an Exif segment (APP1) after its first marker, as a camera writes one: a TIFF
// header and a directory whose one entry says which way up the picture goes.
func withExif(photo []byte) []byte {
	payload := "Exif\x00\x00" + "MM\x00\x2a\x00\x00\x00\x08" +
		"\x00\x01" + "\x01\x12\x00\x03\x00\x00\x00\x01\x00\x01\x00\x00" + "\x00\x00\x00\x00"
	segment := append([]byte{0xff, 0xe1, 0, byte(len(payload) + 2)}, payload...)
	return slices.Concat(photo[:2], segment, photo[2:])
}

// testPort is a port free on the host's IPv6 loopback, where an instance's modules listen.
func testPort(t *testing.T) int {
	t.Helper()
	port, err := freePort()
	if err != nil {
		t.Fatal(err)
	}
	return port
}

// socketFolder is a folder of the test's with a path short enough for a control socket in it, and its user's alone.
func socketFolder(t *testing.T) string {
	t.Helper()
	folder, err := os.MkdirTemp("", "beside-")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	return folder
}

// built builds the module's command named, and gives its program's path.
func built(t *testing.T, name string) string {
	t.Helper()
	return filepath.Join(Build(t, Native(), name), name)
}

// onPort is the address of a service on port of the host's IPv6 loopback.
func onPort(port int) net.Addr {
	return &net.TCPAddr{IP: net.IPv6loopback, Port: port}
}

// runBeside runs program, one of the module's commands, with args, as a service beside the relay, until the test
// ends, when it's told to stop, and must exit with 0. It returns once the command listens at at, and fails the test,
// with the end of what the command wrote to its standard error, when it exits first or doesn't listen within a while.
func runBeside(t *testing.T, at net.Addr, program string, args ...string) {
	t.Helper()
	name, errs := filepath.Base(program), &tail{most: errorTail}
	service := exec.Command(program, args...)
	service.Stderr = errs
	if err := service.Start(); err != nil {
		t.Fatal(err)
	}
	ended := make(chan error, 1)
	go func() { ended <- service.Wait() }()
	stop := func() error {
		_ = service.Process.Signal(syscall.SIGTERM)
		select {
		case err := <-ended:
			return err
		case <-time.After(answerWithin):
			_ = service.Process.Kill()
			<-ended
			return context.DeadlineExceeded
		}
	}
	for began := time.Now(); ; {
		conn, err := net.Dial(at.Network(), at.String())
		if err == nil {
			_ = conn.Close()
			break
		}
		select {
		case err := <-ended:
			t.Fatalf("%s stopped before it listened: %v: %s", name, err, errs.kept)
		case <-time.After(retryAfter):
		}
		if time.Since(began) > answerWithin {
			_ = stop()
			t.Fatalf("%s didn't listen within %v: %s", name, answerWithin, errs.kept)
		}
	}
	t.Cleanup(func() {
		if err := stop(); err != nil {
			t.Errorf("%s didn't stop as it was told to: %v", name, err)
		}
		if t.Failed() {
			t.Logf("%s's log ends:\n%s", name, errs.kept)
		}
	})
}

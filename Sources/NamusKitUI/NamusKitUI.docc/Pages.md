# Pages

See the kit's parts working together: whole screens, each a template filled with the kit's components and wired to
sample data, in every state a person meets it in.

## Overview

A page is the level above the templates. It fills one template with organisms and molecules, keeps what a person
changes in one value, and draws the state it's given from sample data. Pages are internal: the kit's gallery and its
tests use them to show and to check how the parts fit, and an app builds its own screens the same way, from its own
data, words and actions.

### Where pages sit

The pages' folder holds the shell and the pages, the pages by the template they fill, as the templates' folders are:

| Folder | What's in it |
|---|---|
| `Pages/Shell` | The shell a page opens in, the gallery of every page, and the log console |
| `Pages/Lists` | Pages that fill a list or grid template: the product grid and the cart |
| `Pages/Details` | Pages that fill the detail template: a product's page |
| `Pages/Flows` | Pages that fill a step flow or an outcome: checkout and an order's outcome |
| `Pages/Fixtures` | The pages' sample data: a made-up shop, with invented products, people and places |

`PageSamples.swift` lists the pages, each in its folder, and draws each in its gallery state, so the component
gallery and the website's gallery show it with the kit's other samples.

### How a page is made

Each page has three parts, and a test for each before the code:

- **Its states**, an enumeration that conforms to `PageState`: every moment of the screen worth seeing, such as
  loading, results, a product sold out or a failure, and the one its gallery sample starts in.
- **Its value**, a structure that holds what a person changes on the page, such as the filters chosen, a cart's
  lines or the step checkout is at, and works out what the page shows from it: totals, the phase, which actions are
  open. Every change goes through it, so tests drive a page's rules without drawing it.
- **Its view**, which fills the template from the value and draws nothing of its own: the theme decides every
  colour, font, size and corner, and the components every look and motion. Its words are developer words, passed
  as they are with `Text(verbatim:)`, so the kit's string catalogue gains nothing from a page.

Each page has a preview that opens it in the shell, and one gallery sample in its gallery state.

### The shell

`PageShell` draws a page in a navigation stack with three switchers among the toolbar's secondary actions:

- **Look**: the built-in theme family, light or dark, right to left, and the accessibility settings every page must
  answer: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color and the largest text.
- **State**: every state the page can be shown in.
- **Log**: the console, in a sheet, with every entry written below the shell from the level chosen up.

The shell forces each accessibility setting through the same path the theme reads the system's settings by, so a
page looks exactly as it does on a phone with the setting on. Every switch applies at once, with no transition: the
shell adds no motion of its own. `PageGallery` lists every page by its folder and opens each in the shell.

### Accessibility

Every page is read by VoiceOver as its template's container, in the template's order, and its bar of actions as an
action bar. Every page is drawn inside a phone's screen left to right and right to left, and at the largest text
size; its components keep their own labels, traits and reading order. Nothing on a page is told by colour alone: a
sold-out product, a paid placement, a step done, a payment pending, each says so in words.

### Logging

The shell writes under "ui.page": the page, its state, the theme's family and the appearance as it appears, each
state and look it switches to, and the page going. It never writes a page's words, and never the accessibility
settings it forces on, which can say something about a person's health. Pages write nothing of their own: their
templates and components write what happens on them, under their own categories. The console is given the log at
the root, outside the theme, as an app gives its log, so it holds every entry a page writes.

### The shop's pages

The first pages are a shop's way from a product to an order: the product grid opens a product's page, and the cart
goes through checkout to the order's outcome. They hold to an honest shop:

- A paid placement is marked as one on its card, and says why it's there.
- A product sold out shows as sold out, never hidden, and can't be added.
- A price shows against its MRP, inclusive of taxes, with the declarations a listing must make.
- Every fee is a line of the summary from the cart on, and the summary's lines add up to its total; no fee appears
  at the last step.
- Nothing is chosen for a person that costs them: gift wrap starts off, and a coupon is applied only when they
  apply it.
- A way to pay that can't be used for an order, such as paying on delivery over its limit, is turned off with its
  reason.
- A payment is never shown as paid before the shop says so, and nothing on a pending payment asks people to pay
  twice.

### Adding a page

1. Write its tests: its value's rules, its states' phases and entries, its drawing in both directions and how
   VoiceOver reads it.
2. Add its states, its value and its view in the folder of the template it fills.
3. Add it to `PageSample`, in its folder, with its gallery sample and its shell.
4. Add its duty to the log coverage tests and its reading to the accessibility coverage tests.

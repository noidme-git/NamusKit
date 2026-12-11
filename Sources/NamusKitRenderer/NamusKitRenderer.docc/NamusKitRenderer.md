# ``NamusKitRenderer``

Runs an app described in the Namus language, drawn with NamusKitUI's components and themes.

## Overview

NamusKitLanguage reads and validates a project into a `ValidatedApp`. This kit runs it: it keeps its state, asks for
its data, shows its screens on stacks, tabs and sheets, runs its actions, and draws every node with a SwiftUI or
NamusKitUI view. It never parses a definition again and never checks again what the validator proved; at run time it
holds only what a validator can't know ahead: values, a person's taps and the device's state.

Everything fails closed. A formula without a value hides the node it guards and disables or conceals what it
controls. A node the renderer can't draw shows its fallback, or a neutral placeholder. A capability runs only when the
manifest declares it, a kit registered it, the app allows it, and, unless its kit allows any event, a person's own
action started it.

## Topics

### Essentials

- <doc:RunningANamusApp>
- <doc:VerifyingAccessibility>
- ``AppHost``
- ``AppHostModule``
- ``HostedApp``
- ``RendererConfiguration``

### Adding components and screens

- ``ComponentAdapters``
- ``ComponentAdapter``
- ``NativeScreenAdapter``
- ``ResolvedNode``
- ``ResolvedProperties``

### Data and words

- ``DataSourceLoader``
- ``DataSourceRequest``
- ``DataSourceState``
- ``InMemoryDataSources``
- ``StringTable``
- ``BundleStringTable``
- ``InMemoryStringTable``

### Reaching outside the app

- ``BackendClient``
- ``APIBackendClient``
- ``BackendRequest``
- ``PermissionRequester``
- ``SharePresenter``
- ``ShareItem``

### Policy and limits

- ``CapabilityPolicy``
- ``Refusal``
- ``FallbackReason``
- ``RendererLimits``
- ``RendererError``
- ``InAppLinkOpener``
- ``RouteLinkOpener``

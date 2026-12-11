# ``NamusKitApp``

The scaffold an app starts from: kits declare what they need and what they offer, the app lists them once, and the
scaffold starts them in order, routes links and scenes to them, and reports what failed to start.

## Overview

An app built from kits has the same chores at every launch: open stores before the services that read them, start
the services before the screens that show them, carry on when something optional fails, tell every part when the app
goes to the background, and send a tapped link or notification to the screen it's for. NamusKitApp does them once,
from declarations:

- A ``Module`` is one part of the app that starts and stops with it. It names the modules and capabilities it needs
  (``Dependency``), the ``Capability`` values it offers, and the routes and other entries it registers.
- A ``DependencyGraph`` works out the start-up order, and refuses a cycle, a missing provider or two providers of one
  capability with an ``AppError`` that names the modules involved.
- A ``RouteTable`` turns an untrusted link into a typed ``Route``, or refuses it with the reason.
- An ``AppModel`` starts the modules in order, each within a time limit on the app's clock, keeps running when one
  fails, tells the running modules when the app's ``SceneActivity`` changes, opens links and notifications through
  their ``RouteHandler``, and stops the modules in reverse.
- An ``AppRoot`` is the root view of each scene: it installs NamusKitUI's theme and the log, starts the model, and
  shows start-up progress and failures.

Every operation that starts, stops, decides or refuses something writes to the app's log, under "app.lifecycle",
"app.graph", "app.capabilities", "app.routes", "app.scenes" and "app.root": module and route names, durations and
reasons, never a link's text or a parameter's value.

### Getting started

Write a module for each part of the app, list them in an ``AppModel``, and put an ``AppRoot`` at the root of each
scene. <doc:BuildingAnAppFromKits> walks through a small shop app made of three kits.

## Topics

### Articles

- <doc:BuildingAnAppFromKits>

### Modules

- ``Module``
- ``ModuleID``
- ``ModuleContext``
- ``Dependency``
- ``Capability``
- ``AnyCapability``
- ``ModuleTimeouts``

### Running the app

- ``AppModel``
- ``LifecyclePhase``
- ``StartupProgress``
- ``ModuleStatus``
- ``ModuleFailure``
- ``DependencyGraph``
- ``AppError``

### Links and routes

- ``RouteHandler``
- ``RoutePattern``
- ``RouteParameter``
- ``Route``
- ``RouteValue``
- ``RouteTable``
- ``LinkOrigins``
- ``LinkSource``
- ``LinkOutcome``

### Scenes

- ``AppRoot``
- ``SceneActivity``
- ``SceneRole``

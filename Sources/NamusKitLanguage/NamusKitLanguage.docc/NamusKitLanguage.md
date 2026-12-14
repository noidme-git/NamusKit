# ``NamusKitLanguage``

A strict, typed format for describing an app's screens in JSON, and the checks that make a project of it safe to run.

## Overview

A project is a folder of JSON files: an app manifest, screens, fragments, themes, data files, settings, a String
Catalog and a lockfile. Each file is read strictly by a ``DefinitionReader``, and the whole project is checked
against a ``Vocabulary``, the components, capabilities, data providers, native screens and types that kits and the
app register in Swift. What passes becomes a ``ValidatedApp``, which only an ``AppLoader`` makes, and only from the
app's own bundle: nothing from the network can add a screen, a formula or an action.

At run time a renderer reads the app's values through the kit's own seams:

- a ``FormulaEvaluator`` computes formulas over an ``EvaluationScope``, failing closed with a
  ``LanguageError/FormulaFailure``;
- a ``ContentDecoder`` reads an endpoint's or a socket's content as its declared type, holding each value to the
  ``ContentRules`` a runtime holds the values it keeps to, and rebuilds a provider's or a loader's value by the same
  rules;
- a ``SettingsVerifier`` checks a signed remote settings payload, bound to the app, an expiry and a sequence;
- ``ValidatedApp/url(for:arguments:)`` and ``ValidatedApp/url(forLink:arguments:)`` build every request and link URL.

A ``ProjectCheck`` runs the same checks for build tools and writes the ``Lockfile``.

## Topics

### Essentials

- <doc:GettingStarted>
- ``AppLoader``
- ``ValidatedApp``
- ``Vocabulary``
- ``ProjectCheck``

### Registering

- ``ComponentSchema``
- ``Capability``
- ``DataProvider``
- ``NativeScreen``
- ``RecordType``
- ``EnumerationType``
- ``ParameterDeclaration``

### Running

- ``FormulaEvaluator``
- ``EvaluationScope``
- ``ContentDecoder``
- ``ContentRules``
- ``SettingsVerifier``
- ``VerifiedSettings``

### Errors and diagnostics

- ``LanguageError``
- ``Diagnostic``

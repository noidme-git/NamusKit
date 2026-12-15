/// A small project's files that the check accepts once a screen named by its root is added: a manifest with every
/// property 8.8.1 requires, its catalog, and its theme.
enum SmallProject {
    /// The files, each path after `folder`, with a manifest whose root is the screen `root`.
    static func files(in folder: String, root: String = "Home") -> [String: String] {
        [
            folder + "app.nms": "app Shop {\n  edition: 1\n  locales: [\"en\"]\n  root: \(root)()\n"
                + "  sourceLocale: \"en\"\n  stringTable: \"Shop\"\n  theme: \"plain\"\n}\n",
            folder + "Shop.xcstrings": "{\"sourceLanguage\": \"en\", \"strings\": {}, \"version\": \"1.0\"}\n",
            folder + "themes/plain.namus.json": "{\n  \"brand\": { \"accent\": \"#1F5FBF\" },\n"
                + "  \"family\": \"solid\",\n  \"id\": \"plain\",\n  \"kind\": \"theme\",\n  \"namus\": \"0.1\"\n}\n"
        ]
    }
}

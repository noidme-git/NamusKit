/// The names the file format carries, kept in this one place.
///
/// The format is NamusKit's own, so its files carry the family's name, as its modules do: `app.namus.json`, the
/// version key `namus`, `namus.lock.json` and diagnostic codes such as `N0401`. No app's name is ever among them.
enum FileFormat {
    /// The key each file's format version is written under, first in every file.
    static let versionKey = "namus"
    /// The suffix of every definition file, such as `screens/home.namus.json`.
    static let fileSuffix = ".namus.json"
    /// The app manifest's path, at the top of a project.
    static let manifestPath = "app" + fileSuffix
    /// The lockfile's name, at the top of a project.
    static let lockfileName = "namus.lock.json"
    /// The folder in an app's bundle a project is copied into, unless the app names another.
    static let defaultFolder = "Namus"
    /// The letter diagnostic codes begin with, before the group and the case, such as `N0401`.
    static let codePrefix = "N"
    /// The format's name in the titles of its JSON Schemas.
    static let title = "Namus"
}

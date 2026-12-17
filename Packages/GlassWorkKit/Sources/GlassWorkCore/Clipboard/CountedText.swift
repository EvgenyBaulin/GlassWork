/// Chooses the English singular key while leaving other counts to the catalog's localized plural rules.
public enum CountedText {
    public static func choose(
        _ count: Int,
        singular: @autoclosure () -> String,
        plural: @autoclosure () -> String
    ) -> String {
        count == 1 ? singular() : plural()
    }
}

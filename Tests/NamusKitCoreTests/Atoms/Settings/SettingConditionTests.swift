import NamusKitCore
import Testing

struct SettingConditionTests {
    @Test("isOn and isOff hold for the switch's state")
    func switches() {
        #expect(SettingCondition.isOn("a").isMet(by: true))
        #expect(!SettingCondition.isOn("a").isMet(by: false))
        #expect(SettingCondition.isOff("a").isMet(by: false))
        #expect(!SettingCondition.isOff("a").isMet(by: true))
    }

    @Test("equals and differs compare the whole value")
    func values() {
        #expect(SettingCondition.equals("a", "custom").isMet(by: "custom"))
        #expect(!SettingCondition.equals("a", "custom").isMet(by: "auto"))
        #expect(SettingCondition.differs("a", "off").isMet(by: "auto"))
        #expect(!SettingCondition.differs("a", "off").isMet(by: "off"))
        #expect(!SettingCondition.isOn("a").isMet(by: 1))
    }

    @Test("No value never holds, whatever the condition")
    func missing() {
        #expect(!SettingCondition.isOn("a").isMet(by: nil))
        #expect(!SettingCondition.isOff("a").isMet(by: nil))
        #expect(!SettingCondition.differs("a", "x").isMet(by: nil))
    }

    @Test("A condition names the key it reads")
    func key() {
        #expect(SettingCondition.isOn("a.b").key == "a.b")
        #expect(SettingCondition.equals("c", 1).key == "c")
    }
}

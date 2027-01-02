import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import localUnitTest from '../../../test/LocalUnit.test';

const BUNDLE_NAME = 'io.github.warecast.nextorca';
const ABILITY_NAME = 'EntryAbility';

async function tapIfVisible(driver: Driver, id: string, delayMs: number): Promise<boolean> {
  try {
    const target = await driver.findComponent(ON.id(id));
    if (!target) {
      return false;
    }
    await target.click();
    await driver.delayMs(delayMs);
    return true;
  } catch {
    return false;
  }
}

export default function abilityTest(): void {
  localUnitTest();

  describe('PodPilotUiSmokeTest', () => {
    it('launchEntryAbilityAndVerifyShell', 0, async () => {
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      const driver = Driver.create();
      await delegator.startAbility({
        bundleName: BUNDLE_NAME,
        abilityName: ABILITY_NAME
      });
      await driver.delayMs(2000);
      // Dismiss onboarding skip button if shown on a fresh install.
      await tapIfVisible(driver, 'podpilot_onboarding_skip', 600);
      const topAbility = await delegator.getCurrentTopAbility();
      expect(topAbility !== null && topAbility !== undefined).assertTrue();
      expect(topAbility.context.abilityInfo.bundleName).assertEqual(BUNDLE_NAME);
      expect(topAbility.context.abilityInfo.name).assertEqual(ABILITY_NAME);
    });

    it('traversePrimaryTabs', 0, async () => {
      const driver = Driver.create();
      const tabIds: string[] = [
        'podpilot_tab_workspaces',
        'podpilot_tab_agents',
        'podpilot_tab_bots',
        'podpilot_tab_usage',
        'podpilot_tab_feed',
        'podpilot_tab_me'
      ];
      let tappedCount = 0;
      for (let i = 0; i < tabIds.length; i++) {
        const tapped = await tapIfVisible(driver, tabIds[i], 350);
        if (tapped) {
          tappedCount += 1;
        }
      }
      expect(tappedCount > 0).assertTrue();
    });

    it('openAboutSettingsAndCheckUpdateRow', 0, async () => {
      const driver = Driver.create();
      await tapIfVisible(driver, 'podpilot_tab_me', 400);
      const openedAbout = await tapIfVisible(driver, 'podpilot_settings_about', 500);
      expect(openedAbout).assertTrue();
      const updateRow = await driver.findComponent(ON.id('podpilot_about_check_update'));
      expect(updateRow !== null && updateRow !== undefined).assertTrue();
    });
  });
}

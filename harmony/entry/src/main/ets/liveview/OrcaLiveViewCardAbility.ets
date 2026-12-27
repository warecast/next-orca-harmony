import { Available, SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { CardInfo, LiveViewCardExtensionAbility } from '@kit.LiveViewKit';

@Available({ minApiVersion: '26.0.0' })
@SuppressWarnings({ rules: [SuppressWarningsType.COMPATIBILITY] })
export default class OrcaLiveViewCardAbility extends LiveViewCardExtensionAbility {
  onRender(param: Record<string, string>): CardInfo {
    const storage = new LocalStorage(param);
    return {
      pagePath: 'pages/LiveViewCardPage',
      storage: storage
    };
  }
}

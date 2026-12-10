import { Available, SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { CardInfo, LiveViewCardExtensionAbility } from '@kit.LiveViewKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

@Available({ minApiVersion: '26.0.0' })
@SuppressWarnings({ rules: [SuppressWarningsType.COMPATIBILITY] })
export default class OrcaLiveViewCardAbility extends LiveViewCardExtensionAbility {
  onRender(param: Record<string, string>): CardInfo {
    hilog.info(
      0x0001,
      'OrcaLiveViewCard',
      `onRender colorMode=${param['ohos.extra.param.key.colorMode'] ?? ''} fontColor=${param['ohos.extra.param.key.fontColor'] ?? ''} contentWidth=${param['ohos.extra.param.key.contentWidth'] ?? ''} phase=${param['phase'] ?? ''}`
    );
    const storage = new LocalStorage(param);
    return {
      pagePath: 'pages/LiveViewCardPage',
      storage: storage
    };
  }
}

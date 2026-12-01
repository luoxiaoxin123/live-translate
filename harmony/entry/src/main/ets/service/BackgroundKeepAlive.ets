import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'BackgroundKeepAlive';

/**
 * Manages HarmonyOS continuous background task so audio capture & WebSocket
 * translation stay alive when the user switches to other apps.
 */
export class BackgroundKeepAlive {
  private running: boolean = false;

  async start(context: common.UIAbilityContext): Promise<void> {
    if (this.running) {
      return;
    }
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: context.abilityInfo.bundleName,
            abilityName: context.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        context,
        backgroundTaskManager.BackgroundMode.AUDIO_RECORDING,
        agent
      );
      this.running = true;
      hilog.info(DOMAIN, TAG, 'Continuous AUDIO_RECORDING background task started');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'startBackgroundRunning failed (non-fatal): %{public}s', String(err));
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.running) {
      return;
    }
    this.running = false;
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      hilog.info(DOMAIN, TAG, 'Continuous background task stopped');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'stopBackgroundRunning failed: %{public}s', String(err));
    }
  }
}

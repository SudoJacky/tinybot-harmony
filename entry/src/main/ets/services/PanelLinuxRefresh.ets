import { PanelInputs } from '../model/PanelContract';
import { linuxActionId } from '../model/LinuxAction';
import { Cancellation } from './Cancellation';

export type PanelLinuxRunner = (workspaceId: string, actionId: string, inputs: PanelInputs,
  cancellation: Cancellation, validateOnly: boolean) => Promise<Object>;

// The application supplies the local authority. A panel cannot request a
// different workspace or construct an executable job from its own JSON.
export class PanelLinuxRefresh {
  private static runners: Map<string, PanelLinuxRunner> = new Map<string, PanelLinuxRunner>();

  static install(root: string, run: PanelLinuxRunner): void { PanelLinuxRefresh.runners.set(root, run); }

  static async run(path: string, id: string, inputs: PanelInputs, signal: Cancellation, validateOnly: boolean): Promise<Object> {
    signal.check();
    const slash = path.lastIndexOf('/');
    const run = PanelLinuxRefresh.runners.get(path.slice(0, slash));
    const owner = path.slice(slash + 1);
    if (!run || slash < 1 || !/^[A-Za-z0-9_-]{1,128}$/.test(owner) || !linuxActionId(id)) {
      throw new Error('Linux panel tool unavailable in this workspace');
    }
    return run(owner, id, inputs, signal, validateOnly);
  }
}

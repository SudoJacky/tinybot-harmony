import { Diagnostics } from '../model/Diagnostics';
import { Want } from '@kit.AbilityKit';

export type LaunchAction = 'new-chat' | 'voice-input' | 'continue-chat' | 'board-widget';
export interface WidgetLaunch { id: string; action: string; }

// Keep the latest explicit launch intent until both the foreground and loaded page can receive it.
export class LaunchActions {
  private static pending?: LaunchAction;
  private static widget?: WidgetLaunch;
  private static threadId?: string;
  private static foreground: boolean = false;
  private static listener?: () => void;

  static receive(want: Want): void {
    const parameters = want.parameters;
    let action = parameters?.['tinybotAction'];
    let mode = parameters?.['widgetAction'];
    const systemId = parameters?.['ohos.extra.param.key.form_identity'];
    const envelope = parameters?.['params'];
    // Router events from the launcher wrap FormLink parameters in a JSON string.
    if (systemId !== undefined && typeof envelope === 'string') {
      try {
        const link = JSON.parse(envelope) as Record<string, string>;
        action = link.tinybotAction; mode = link.widgetAction;
      } catch (error) { Diagnostics.log('warn', 'widget', 'invalid_route', {}, error as Error); return; }
    }
    const editor = parameters?.['formId'];
    const id = action === 'board-widget' ? String(systemId || parameters?.['widgetId'] || '') : editor;
    if ((action === 'board-widget' || (!action && editor)) && typeof id === 'string' && /^\d{1,20}$/.test(id)) {
      LaunchActions.widget = { id: id, action: mode === 'refresh' || mode === 'open' ? mode as string : 'choose' };
      LaunchActions.pending = 'board-widget'; LaunchActions.notify(); return;
    }
    if (action !== 'new-chat' && action !== 'voice-input' && action !== 'continue-chat') { return; }
    LaunchActions.pending = action as LaunchAction;
    const threadId = want.parameters?.['tinybotThreadId'];
    LaunchActions.threadId = action === 'continue-chat' && typeof threadId === 'string' ? threadId : undefined;
    LaunchActions.notify();
  }

  static setForeground(foreground: boolean): void {
    LaunchActions.foreground = foreground;
    LaunchActions.notify();
  }

  static subscribe(listener: () => void): () => void {
    LaunchActions.listener = listener;
    LaunchActions.notify();
    return () => { if (LaunchActions.listener === listener) { LaunchActions.listener = undefined; } };
  }

  static take(): LaunchAction | undefined {
    if (!LaunchActions.foreground) { return undefined; }
    const action = LaunchActions.pending; LaunchActions.pending = undefined; return action;
  }

  static takeWidget(): WidgetLaunch | undefined {
    const widget = LaunchActions.widget; LaunchActions.widget = undefined; return widget;
  }

  static peek(): LaunchAction | undefined { return LaunchActions.pending; }

  static isForeground(): boolean { return LaunchActions.foreground; }

  static takeThreadId(): string | undefined {
    const id = LaunchActions.threadId; LaunchActions.threadId = undefined; return id;
  }

  private static notify(): void {
    if (LaunchActions.foreground && LaunchActions.pending) { LaunchActions.listener?.(); }
  }
}

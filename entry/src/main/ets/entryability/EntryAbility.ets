import { Diagnostics } from '../model/Diagnostics';
import { configureNativeDiagnosticLog } from '../services/NativeDiagnosticLog';
import lazy { ShareInbox } from '../services/NativeActions';
import { LanguagePreferences } from '../services/LanguagePreferences';
import { AppearancePreferences } from '../services/AppearancePreferences';
import lazy { configureBackupPreferenceRefresh } from '../services/BackupDeviceState';
import lazy { McpOAuth } from '../services/McpOAuth';
import { LaunchActions } from '../services/LaunchActions';
import lazy { DeveloperDiagnostics } from '../services/DeveloperDiagnostics';

import { hostedPrivacy } from '../services/HostedPrivacy';
import lazy { autoCloudBackup } from '../services/AutoCloudBackup';
import lazy { backgroundGeneration } from '../services/BackgroundGeneration';
import lazy { completionNotifications } from '../services/CompletionNotifications';
import lazy { WebUiPreflight } from '../services/WebUiPreflight';
import lazy { PreviewCapture } from '../services/PreviewCapture';
import { ApiLevel } from '../common/ApiLevel';
import { IS_PC, IS_TABLET, WORKBENCH_HEADER_HEIGHT } from '../common/DeviceForm';
/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { AbilityConstant, common, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

const PC_MIN_WINDOW_WIDTH: number = 360;
const PC_MIN_WINDOW_HEIGHT: number = 360;

// Required by Pen Kit's system-provided handwriting component.
declare namespace globalThis {
  let _brushEngineContext: common.UIAbilityContext;
}

export default class EntryAbility extends UIAbility {
  private windowStage?: window.WindowStage;
  private mainWindow?: window.Window;
  private servicesStarted: boolean = false;
  private pendingWants: Want[] = [];
  private abilityForeground: boolean = false;
  private pcWindowVisible: boolean = true;
  private observingTitleButtons: boolean = false;

  private windowLifecycle = (event: window.WindowStageLifecycleEventType): void => {
    if (event === window.WindowStageLifecycleEventType.SHOWN) { this.pcWindowVisible = true; }
    else if (event === window.WindowStageLifecycleEventType.HIDDEN) { this.pcWindowVisible = false; }
    else { return; }
    // Minimizing hides the window while the ability and its transfers keep running.
    if (this.servicesStarted) { completionNotifications.setForeground(this.abilityForeground && this.pcWindowVisible); }
    AppStorage.setOrCreate('tinybot.pcWindowVisible', this.pcWindowVisible);
    Diagnostics.log('info', 'app', 'pc_window_visibility', { visible: this.pcWindowVisible });
  };

  private async setPcWindowLimits(mainWindow: window.Window): Promise<void> {
    try {
      let limits: window.WindowLimits;
      if (ApiLevel.sdk >= 22) {
        limits = { minWidth: PC_MIN_WINDOW_WIDTH, minHeight: PC_MIN_WINDOW_HEIGHT, pixelUnit: window.PixelUnit.VP };
      } else {
        const ui = mainWindow.getUIContext();
        limits = { minWidth: Math.ceil(ui.vp2px(PC_MIN_WINDOW_WIDTH)), minHeight: Math.ceil(ui.vp2px(PC_MIN_WINDOW_HEIGHT)) };
      }
      const applied = await mainWindow.setWindowLimits(limits);
      Diagnostics.log('info', 'app', 'pc_window_limits', { width: applied.minWidth, height: applied.minHeight,
        unit: ApiLevel.sdk >= 22 ? 'vp' : 'px' });
    } catch (error) {
      Diagnostics.log('error', 'app', 'pc_window_limits_failed',
        { width: PC_MIN_WINDOW_WIDTH, height: PC_MIN_WINDOW_HEIGHT, unit: 'vp' }, error as Error);
    }
  }

  private refreshFreeWindow = (): void => {
    const mainWindow = this.mainWindow;
    if (!mainWindow) { return; }
    try {
      const freeWindow = ApiLevel.sdk >= 22 ? mainWindow.isInFreeWindowMode() :
        mainWindow.getWindowStatus() === window.WindowStatusType.FLOATING;
      AppStorage.setOrCreate('tinybot.freeWindow', freeWindow);
      if (this.observingTitleButtons) { this.updateTitleButtons(mainWindow.getTitleButtonRect()); }
    } catch (error) {
      Diagnostics.log('warn', 'navigation', 'free_window_query_failed', undefined, error as Error);
    }
  };

  private updateTitleButtons = (rect: window.TitleButtonRect): void => {
    // TitleButtonRect is already in vp. "right" is the gap to the window edge.
    const decorated = IS_PC || AppStorage.get<boolean>('tinybot.freeWindow') === true;
    const inset = decorated && rect.width > 0 && rect.height > 0 ? Math.ceil(rect.width + rect.right) : 0;
    AppStorage.setOrCreate('tinybot.windowButtonInset', inset);
  };

  private integrateTitleBar(mainWindow: window.Window): void {
    try {
      mainWindow.on('windowTitleButtonRectChange', this.updateTitleButtons);
      this.observingTitleButtons = true;
      mainWindow.setWindowDecorHeight(WORKBENCH_HEADER_HEIGHT);
      mainWindow.setWindowDecorVisible(false);
      this.updateTitleButtons(mainWindow.getTitleButtonRect());
    } catch (error) {
      Diagnostics.log('warn', 'navigation', 'window_title_setup_failed', undefined, error as Error);
      this.stopTitleButtons();
      try { mainWindow.setWindowDecorVisible(true); }
      catch (restoreError) {
        Diagnostics.log('error', 'navigation', 'window_title_restore_failed', undefined, restoreError as Error);
      }
    }
  }

  private stopTitleButtons(): void {
    if (!this.observingTitleButtons) { return; }
    this.observingTitleButtons = false;
    AppStorage.setOrCreate('tinybot.windowButtonInset', 0);
    try { this.mainWindow?.off('windowTitleButtonRectChange', this.updateTitleButtons); }
    catch (error) { Diagnostics.log('warn', 'navigation', 'window_title_unobserve_failed', undefined, error as Error); }
  }

  // Pages paint under the status bar. Keep it transparent so the background follows system transitions.
  private async applySystemBars(): Promise<void> {
    if (!this.mainWindow) {
      return;
    }
    const dark = AppStorage.get<boolean>('tinybot.appearance.dark') === true;
    try { this.mainWindow.setWindowBackgroundColor(dark ? '#151719' : '#F7F8FA'); }
    catch (error) { Diagnostics.log('error', 'app', 'bar_failed', undefined, error as Error); }
    if (IS_PC) { return; }
    try {
      await this.mainWindow.setWindowSystemBarProperties({ statusBarColor: '#00000000',
        navigationBarColor: '#00000000', statusBarContentColor: dark ? '#FFFFFF' : '#000000' });
    } catch (error) { Diagnostics.log('error', 'app', 'bar_failed', undefined, error as Error); }
  }

  onConfigurationUpdate(config: Configuration): void {
    LanguagePreferences.refresh();
    AppearancePreferences.refresh(config);
    // The callback receives the new theme before context.config is refreshed.
    this.applySystemBars();
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    configureNativeDiagnosticLog();
    globalThis._brushEngineContext = this.context;
    LanguagePreferences.initialize(this.context);
    AppearancePreferences.initialize(this.context);
    this.pendingWants.push(want);
    // AppGallery presents startup consent automatically. A second request would stack two system dialogs.
    hostedPrivacy.initialize(this.context, (allowed: boolean) => {
      if (allowed) { this.startServices(); }
      else if (this.servicesStarted) { DeveloperDiagnostics.stop(); }
    });
    Diagnostics.log('info', 'app', 'created');
  }





  private startServices(): void {
    if (!this.servicesStarted) {
      this.servicesStarted = true;
      DeveloperDiagnostics.initialize(this.context);
      configureBackupPreferenceRefresh(() => {
        AppearancePreferences.initialize(this.context); AppearancePreferences.activate();
        LanguagePreferences.initialize(this.context);
      });
      this.setServicesForeground(this.abilityForeground);
      // ArkWeb initializes with the first Web view; native chat needs no engine prewarm.
    }
    DeveloperDiagnostics.setForeground(this.abilityForeground);
    for (const want of this.pendingWants) { this.receiveWant(want); }
    this.pendingWants = [];
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hostedPrivacy.refresh('new_want');
    if (!hostedPrivacy.allowed) { this.pendingWants.push(want); return; }
    this.receiveWant(want);
  }

  private receiveWant(want: Want): void {
    if (want.uri) { McpOAuth.receive(want.uri); }
    if (want.action === 'ohos.want.action.sendData') {
      ShareInbox.receive(want, this.context.getApplicationContext().filesDir);
    }
    LaunchActions.receive(want);
  }

  onDestroy(): void {
    if (this.servicesStarted) {
      autoCloudBackup.dispose();
      completionNotifications.dispose();
      backgroundGeneration.dispose();
    }
    hostedPrivacy.dispose();
    if (this.servicesStarted) { DeveloperDiagnostics.stop(); }
    Diagnostics.log('info', 'app', 'destroyed');
  }

  private attachMainWindow(stage: window.WindowStage): void {
    try { this.mainWindow = stage.getMainWindowSync(); }
    catch (error) {
      this.mainWindow = undefined;
      Diagnostics.log('warn', 'app', 'window_lookup_failed', undefined, error as Error);
      return;
    }
    this.refreshFreeWindow();
    try { this.mainWindow.on('windowStatusChange', this.refreshFreeWindow); }
    catch (error) { Diagnostics.log('warn', 'navigation', 'free_window_observe_failed', undefined, error as Error); }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    Diagnostics.log('info', 'app', 'window_created');

    if (IS_PC) {
      this.pcWindowVisible = true;
      AppStorage.setOrCreate('tinybot.pcWindowVisible', true);
      try { windowStage.on('windowStageLifecycleEvent', this.windowLifecycle); }
      catch (error) { Diagnostics.log('error', 'app', 'pc_window_observe_failed', undefined, error as Error); }
    }

    this.windowStage = windowStage;
    AppStorage.setOrCreate('tinybot.freeWindow', false);
    this.attachMainWindow(windowStage);
    windowStage.loadContent('pages/Index', (err) => {
      if (this.windowStage !== windowStage) { return; }
      if (err.code) {
        Diagnostics.log('error', 'app', 'window_failed', undefined, err);
        return;
      }
      Diagnostics.log('info', 'app', 'window_loaded');
      if (!this.mainWindow) { this.attachMainWindow(windowStage); }
      if (this.mainWindow && (IS_PC || IS_TABLET)) { this.integrateTitleBar(this.mainWindow); }
      if (this.mainWindow && (IS_PC || AppStorage.get<boolean>('tinybot.freeWindow') === true)) {
        this.setPcWindowLimits(this.mainWindow);
      }
      AppearancePreferences.activate();
      this.applySystemBars();
    });
  }

  onWindowStageWillDestroy(windowStage: window.WindowStage): void {
    this.windowStage = undefined;
    this.stopTitleButtons();
    try { this.mainWindow?.off('windowStatusChange', this.refreshFreeWindow); }
    catch (error) { Diagnostics.log('warn', 'navigation', 'free_window_unobserve_failed', undefined, error as Error); }
    if (IS_PC) {
      try { windowStage.off('windowStageLifecycleEvent', this.windowLifecycle); }
      catch (error) { Diagnostics.log('error', 'app', 'pc_window_unobserve_failed', undefined, error as Error); }
    }
  }

  onWindowStageDestroy(): void {
    this.windowStage = undefined;
    this.mainWindow = undefined;
    hostedPrivacy.onPageHide();
    // Main window is destroyed, release UI related resources
    Diagnostics.log('info', 'app', 'window_destroyed');
  }

  private setServicesForeground(foreground: boolean): void {
    if (foreground) { autoCloudBackup.setForeground(true); }
    completionNotifications.setForeground(foreground && this.pcWindowVisible);
    WebUiPreflight.setForeground(foreground);
    PreviewCapture.setForeground(foreground);
    backgroundGeneration.setForeground(foreground);
  }

  onForeground(): void {
    this.abilityForeground = true;
    if (this.servicesStarted) {
      this.setServicesForeground(true);
      // Index.onPageShow checks privacy before refreshing account and business state.
      if (hostedPrivacy.allowed) { DeveloperDiagnostics.setForeground(true); }
    }
    AppStorage.setOrCreate('tinybot.foreground', true);
    LaunchActions.setForeground(true);
    LanguagePreferences.refresh();
    // Ability has brought to foreground
    Diagnostics.log('info', 'app', 'foreground');
  }

  onBackground(): void {
    this.abilityForeground = false;
    hostedPrivacy.onPageHide();
    if (this.servicesStarted) {
      autoCloudBackup.onBackground();
      this.setServicesForeground(false);
      DeveloperDiagnostics.setForeground(false);
    }
    AppStorage.setOrCreate('tinybot.foreground', false);
    LaunchActions.setForeground(false);
    // Ability has back to background
    Diagnostics.log('info', 'app', 'background');
  }
}

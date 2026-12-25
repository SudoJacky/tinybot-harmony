import { showNotice } from '../common/Toast';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { PageStyles } from '../common/PageStyles';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { thirdPartyLicensesPanel } from './ThirdPartyLicensesPanel';
import { LegalDocumentPanel } from './LegalDocumentPanel';
import { readAppInformation } from '../services/AppInformation';
import { Motion, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, GroupCard, NavRow, rowDivider, sectionHeading } from '../common/Widgets';
import { HelpDemo } from './HelpDemo';
import { HelpDemoKind } from '../model/HelpTutorial';
import { DeveloperGate, Diagnostics } from '../model/Diagnostics';
import { DeveloperDiagnostics } from '../services/DeveloperDiagnostics';
import { DeveloperPanel } from './DeveloperPanel';
import { Btn } from '../common/Theme';
import { Announcements, announcements } from '../services/Announcements';
import { MarkdownView } from './MarkdownView';
import { FeedbackPanel } from './FeedbackPanel';
import { DiagnosticLogsCard } from './DiagnosticLogsCard';

const QQ_GROUP_NUMBER: string = '337943922';
const QQ_GROUP_INVITE_URL: string = 'https://qm.qq.com/q/lqgqSxGCK4';

export function supportTitle(page: string): string {
  if (page === 'developer') { return t('开发者模式'); }
  if (page === 'help') { return t('使用帮助'); }
  if (page === 'updates') { return t('更新说明'); }
  if (page === 'announcements') { return t('公告'); }
  if (page === 'feedback') { return t('反馈与建议'); }
  if (page === 'guide') { return t('首次使用指引'); }
  if (page === 'licenses') { return t('第三方开源许可协议'); }
  if (page === 'privacy') { return t('隐私政策'); }
  if (page === 'terms') { return t('用户协议'); }
  return t('关于 Tinybot');
}

@Component
export struct SupportPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop page: string = 'about';
  @State private version: string = '';
  @State private announcementService: Announcements = announcements;
  @State private error: string = '';
  @State private copyingGroup: boolean = false;
  @State private openingGroup: boolean = false;
  @State private groupError: string = '';
  @State private showDeveloperPassword: boolean = false;
  @State private developerPassword: string = '';
  @State private developerError: string = '';
  private developerGate: DeveloperGate = new DeveloperGate();
  onOpen: (page: string) => void = () => {};
  onClose: () => void = () => {};

  aboutToDisappear(): void { this.cancelDeveloperUnlock(); }
  private cancelDeveloperUnlock(): void {
    this.developerPassword = ''; this.developerError = ''; this.developerGate.cancel();
  }
  private versionTapped(): void {
    if (AppStorage.get<boolean>('tinybot.developer.enabled')) { this.onOpen('developer'); return; }
    if (this.developerGate.tap(Diagnostics.now())) { this.developerPassword = ''; this.developerError = ''; this.showDeveloperPassword = true; }
  }
  private unlockDeveloper(): void {
    const password = this.developerPassword; this.developerPassword = '';
    if (!this.developerGate.verify(password, Diagnostics.now())) {
      const remaining = this.developerGate.remaining(Diagnostics.now());
      this.developerError = remaining > 0 ? t('尝试次数过多，请 {0} 秒后重试。', [remaining]) : t('密码不正确。'); return;
    }
    try { DeveloperDiagnostics.enable(); this.showDeveloperPassword = false; this.onOpen('developer'); }
    catch (error) { this.developerError = t('诊断操作失败：{0}', [(error as Error).message]); }
  }
  @Builder
  developerPasswordSheet() {
    Column({ space: Space.md }) {
      TextInput({ text: this.developerPassword, placeholder: t('开发者密码') }).type(InputType.Password).id('developer-password')
        .fontFamily(this.appearance.fontFamily).enterKeyType(EnterKeyType.Done).onSubmit(() => this.unlockDeveloper())
        .onChange((value: string) => { this.developerPassword = value; })
      if (this.developerError) {
        noticeBanner({ appearance: this.appearance, text: this.developerError, compId: 'developer-password-error' })
      }
      Button(t('开启开发者模式')).fontFamily(this.appearance.fontFamily).id('developer-unlock').attributeModifier(Btn.primary)
        .width('100%').onClick(() => this.unlockDeveloper())
    }.width('100%').padding(Space.page)
  }

  private async openWebsite(url: string): Promise<void> {
    try {
      await (this.getUIContext().getHostContext() as common.UIAbilityContext)
        .startAbility({ action: 'ohos.want.action.viewData', uri: url });
    } catch (error) {
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('无法打开系统浏览器。'),
        message: url + '\n' + (error as Error).message,
        confirm: { value: t('关闭'), action: () => {} } });
    }
  }

  private async copyGroupNumber(): Promise<void> {
    if (this.copyingGroup) { return; }
    this.copyingGroup = true; this.groupError = '';
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, QQ_GROUP_NUMBER));
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        message: t('群号已复制，请在 QQ 中搜索群号加入。') });
    } catch (error) {
      this.groupError = t('复制群号失败：{0}', [(error as Error).message]);
    } finally { this.copyingGroup = false; }
  }

  private async openGroupInvite(): Promise<void> {
    if (this.openingGroup) { return; }
    this.openingGroup = true; this.groupError = '';
    try {
      // Let the system resolve Tencent's invite URL; a browser can handle it when no app matches.
      await (this.getUIContext().getHostContext() as common.UIAbilityContext)
        .openLink(QQ_GROUP_INVITE_URL, { appLinkingOnly: false });
    } catch (error) {
      this.groupError = t('无法打开加群链接，请复制群号后在 QQ 中搜索。原因：{0}', [(error as Error).message]);
    } finally { this.openingGroup = false; }
  }

  aboutToAppear(): void {
    if (this.page !== 'about') { return; }
    try {
      const info = readAppInformation();
      this.version = info.versionName + ' (' + info.versionCode + ')';
    } catch (error) {
      this.error = t('无法读取应用版本：{0}', [(error as Error).message]);
    }
  }

  @Builder
  article(title: string, body: string, demo: HelpDemoKind | '' = '') {
    GroupCard() {
      Column({ space: Space.sm }) {
        Text(title).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .width('100%')
        if (demo !== '') { HelpDemo({ kind: demo as HelpDemoKind }) }
        Text(body).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary')).lineHeight(22).width('100%')
      }.alignItems(HorizontalAlign.Start).width('100%').padding(Space.lg)
    }
  }

  @Builder
  about() {
    Column({ space: Space.sm }) {
      Image($r('app.media.tinybot_icon')).width(72).height(72).borderRadius(18).accessibilityLevel('no')
      Text('Tinybot').fontFamily(this.appearance.fontFamily).fontSize(Font.headline).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
      Text(t('你的随身 AI 助手')).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
      if (this.version) {
        Text(t('版本 {0}', [this.version])).fontFamily(this.appearance.fontFamily).id('about-version').fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          .onClick(() => this.versionTapped())
          .bindSheet($$this.showDeveloperPassword, this.developerPasswordSheet(), { radius: Radius.sheet, title: { title: t('开启开发者模式') }, height: SheetSize.FIT_CONTENT,
            dragBar: true, keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE, systemMaterial: this.appearance.surface,
            onDisappear: () => this.cancelDeveloperUnlock() })
      }
    }.width('100%').padding({ top: Space.lg, bottom: Space.xl })
    DiagnosticLogsCard()
    this.article(t('开源共建'), t('Tinybot 是一款开源软件，遵循 Apache 2.0 许可证。欢迎社区参与维护、改进翻译、报告问题，以及通过 Pull Request 提交代码，一起让 Tinybot 变得更好。'))
    GroupCard() {
      Column() {
        NavRow({ title: t('GitHub 仓库'), icon: $r('sys.symbol.link'), subtitle: 'SudoJacky/tinybot-harmony', compId: 'about-github',
          onTap: () => this.openWebsite('https://github.com/SudoJacky/tinybot-harmony') })
        rowDivider()
        NavRow({ title: t('反馈与建议'), icon: $r('sys.symbol.ellipsis_message'), compId: 'about-feedback',
          onTap: () => this.onOpen('feedback') })
        rowDivider()
        NavRow({ title: t('QQ 交流群'), icon: $r('sys.symbol.person_2'), subtitle: t('{0} · 点击加群', [QQ_GROUP_NUMBER]),
          compId: 'about-qq-group', disabled: this.openingGroup || this.copyingGroup,
          actionLabel: t('复制群号'), actionId: 'about-copy-qq-group',
          onTap: () => this.openGroupInvite(), onAction: () => this.copyGroupNumber() })
        if (this.groupError) {
          noticeBanner({ appearance: this.appearance, text: this.groupError, compId: 'about-qq-group-error',
            margin: { left: Space.md, right: Space.md, bottom: Space.sm } })
        }
      }
    }
    GroupCard() {
      Column() {
        NavRow({ title: t('更新说明'), icon: $r('sys.symbol.doc_text'), compId: 'open-release-notes', onTap: () => this.onOpen('updates') })
        rowDivider()
        NavRow({ title: t('公告'), icon: $r('sys.symbol.speaker_wave_2'), compId: 'open-announcements', onTap: () => this.onOpen('announcements') })
        rowDivider()
        NavRow({ title: t('评分和评论'), icon: $r('sys.symbol.star'), compId: 'open-about-rating', onTap: () => this.onOpen('rating') })
        rowDivider()
        NavRow({ title: t('首次使用指引'), image: $r('app.media.tinybot'), compId: 'open-startup-guide', onTap: () => this.onOpen('guide') })
      }
    }
    sectionHeading({ appearance: this.appearance, title: t('协议与政策') })
    GroupCard() {
      Column() {
        NavRow({ title: t('用户协议'), icon: $r('sys.symbol.doc_plaintext'), compId: 'user-agreement', onTap: () => this.onOpen('terms') })
        rowDivider()
        NavRow({ title: t('隐私政策'), icon: $r('sys.symbol.lock'), compId: 'privacy-policy',
          onTap: () => this.onOpen('privacy') })
        rowDivider()
        NavRow({ title: t('撤回隐私授权'), icon: $r('sys.symbol.lock'), compId: 'revoke-privacy-consent',
          onTap: () => this.onOpen('revoke-privacy') })
        rowDivider()
        NavRow({ title: 'Apache License 2.0', icon: $r('sys.symbol.doc'), compId: 'about-project-license',
          onTap: () => this.openWebsite('https://github.com/SudoJacky/tinybot-harmony/blob/main/LICENSE') })
        rowDivider()
        NavRow({ title: t('第三方开源许可协议'), icon: $r('sys.symbol.doc_text'), compId: 'open-third-party-licenses',
          onTap: () => this.onOpen('licenses') })
      }
    }
    this.article(t('免责声明'), t('本软件按“现状”提供；除适用法律要求或书面约定外，不提供任何明示或默示担保。相关责任限制以 Apache 2.0 许可证为准。AI 生成内容可能不准确，请自行核实重要信息，审慎执行工具操作，并备份重要数据。你所连接的模型及其他第三方服务，其可用性、费用与数据处理规则由相应服务商决定。'))
    Column() {
      Button('苏ICP备2026078369号-1A', { type: ButtonType.Normal, stateEffect: true })
        .id('about-icp-filing').fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
        .fontColor(this.appearance.accent).backgroundColor(Color.Transparent).width('100%').height(32)
        .responseRegion({ x: 0, y: -12, width: '100%', height: 44 })
        .onClick(() => this.openWebsite('https://beian.miit.gov.cn'))
      Text('Copyright © 2026 Tinybot. All rights reserved.').fontFamily(this.appearance.fontFamily).id('about-copyright')
        .fontSize(Font.caption).fontColor($r('app.color.text_tertiary')).textAlign(TextAlign.Center).width('100%')
    }.width('100%').padding({ bottom: Space.sm })
  }

  @Builder
  help() {
    GroupCard() {
      NavRow({ title: t('首次使用指引'), subtitle: t('配置模型服务'), image: $r('app.media.tinybot'),
        compId: 'help-startup-guide', onTap: () => this.onOpen('guide') })
    }
    this.article(t('开始对话'), t('在“设置 → 添加模型服务”选择服务商，填写自己的 API Key 和模型并保存。点聊天顶部选择模型，就可以直接问“你生成的文件去哪找？”等使用问题。'), 'chat')
    this.article(t('附件与语音'), t('点击输入框的“+”添加图片或文档；图片需要支持视觉的模型。点击麦克风切换到按住说话，按住录音、松开发送；滑到左侧取消后松手可取消，滑到右侧编辑后松手可修改文字。点击键盘按钮可返回文字输入。'), 'attachments')
    this.article(t('让助手记住偏好'), t('在“设置 → 助手偏好 → 称呼与回答偏好”填写个人偏好；在“记忆与上下文 → 管理长期记忆”中查看、编辑或删除记忆。'), 'preferences')
    this.article(t('文件与备份'), t('在“设置 → 备份与恢复”创建或恢复备份。华为云每个账号只保留一份配置，新备份验证后会删除旧备份。WebDAV 每台设备保留最近 3 个版本。连接凭据使用华为账号信息加密，换设备需登录同一账号。'), 'backup')
    this.article(t('连接失败时'), t('检查服务地址、模型名称、API Key 和网络连接。失败提示会保留在聊天中，可修改后重试；模型服务的额度与计费请在服务商处查看。'), 'failure')
  }

  @Builder
  updates() {
    this.article(t('1.4.1 · 2026-12-22'), t('新增 OpenRouter、硅基流动、Vercel AI Gateway、OpenCode Go、Command Code 和 OpenDesign，可查看支持查询的账户余额和订阅剩余额度。支持从 SkillHub 中国站查找技能，可用表单或 JSON 配置 MCP 服务。'))
    this.article(t('1.4.0 · 2026-12-17'), t('新增 Linux 沙盒，可在本机运行 Python、Node.js 和 Shell。打开项目入口脚本即可自动导入同目录和子目录中的文件。支持预览网页、安装依赖、把脚本保存为工具，还可自定义系统提示词和模型别名。加入用户体验改进计划后，可评价回答并自动分享脱敏的使用统计。'))
    this.article(t('1.3.10 · 2026-12-13'), t('短对话也能整理记忆，可按对话、项目或全局范围保存并回看原文。工作区支持新建 PPT、与助手一起写、修改表格和图表数据。新增对话目录，可查找草稿和排队消息。改进二合一设备的键盘操作和分栏阅读体验。'))
    this.article(t('1.3.9 · 2026-12-08'), t('减少长对话滚动和历史搜索时的重复处理。工作区支持按名称、修改时间和大小排序。分享长图时可查看进度并取消。修复重复导入备份时把相同会话误判为冲突的问题。'))
    this.article(t('1.3.8 · 2026-12-02'), t('PPT 预览支持编辑文字、渐变背景、阴影和图层，也可以添加批注。2in1 支持鼠标拖动元素、沿边缩放和右键菜单。配对设备在线时可切换执行设备。模型列表显示已知的输入输出能力和 token 上限，发现模型时可按搜索结果全选。工作区支持导入任意类型的文件。'))
    this.article(t('1.3.7 · 2026-12-01'), t('在原会话中改写消息、重新生成回答并切换版本。在 PPT 预览中拖动和缩放对象，注明改稿要求后加入对话。新增应用内使用指南和扫描 PDF 强制 OCR，改进会话保存与诊断日志恢复。'))
    this.article(t('1.3.6 · 2026-11-29'), t('把自定义看板卡片添加到桌面，可直接翻牌、查询余额，在编辑面板输入内容后自动同步。会话可选择消息并导出为 Markdown 或三种样式的 PNG 图片。改善交互卡片和文件预览加载时的过渡。'))
    this.article(t('1.3.1 · 2026-11-13'), t('会话、配置、用量和生活看板迁入本机加密数据库。华为云空间和 WebDAV 支持按设备选择历史备份恢复，冲突会话可另存副本。新增文件预览批注、离线图表和可编辑的 PowerPoint 图表。优化手机输入区、空会话右滑侧栏、平板工作区与快捷键。移除本地小程序和提示词模板入口。'))
    this.article(t('1.3.0 · 2026-11-08'), t('升级生活看板：支持交互 HTML 卡片、12 列网格、长按拖动和调整大小，改善看板与卡片内部的滑动配合，避免编辑时误触下拉刷新。新增模型服务余额查询与余额看板；优化手机和平板布局，修复设置分类切换、返回对话后输入按钮异常放大和看板预览重复。内置 Widget、Widget Design 与 Canvas Skills，按需读取创建规范和参考资料。支持离线数学公式显示和拍照附件。完整备份纳入生活看板、小程序、设置、用量及加密连接凭据；自动与手动备份共用一份云端文件，恢复时自动下载并合并，保留本机已有数据。隐私授权、系统权限和华为账号登录仍需在新设备完成。'))
    this.article(t('1.2.3 · 2026-10-30'), t('新增退后台自动云备份，已登录并开启 Tinybot 云空间时默认启用，可在备份设置关闭，上传状态清晰可见。隐私等待页新增“继续授权”入口。修复聊天输入、会话切换与 Markdown 渲染回调问题；浏览器和文档提取按需加载，改善启动时的初始化。修复光感材质能力误判，完善网络状态权限与共享文件夹重新授权提示。自动备份受系统后台时限约束，卸载前请确认已上传。'))
    this.article(t("1.2.2 · 2026-10-29"), t("支持多个会话并行执行任务、后台传输与完成通知。小程序可在实验室开启，支持数据保存、更新、重命名和移除后恢复，列表新增分类数量、相对时间和下拉刷新。支持系统文档分享与拖入附件，每条消息最多 10 个附件，文档保留原件并按需读取。新增全屏预览与实际页面验证，优化内置必应搜索和服务设置，增加 QQ 社区与评价邀请。模型 API Key 随华为账号加密备份，同账号可恢复。修复旧小程序清单兼容、恢复后模型服务未注册、后台预览误超时、平板侧栏空白及菜单背景缺失，改善工具响应、大内容处理和配置兼容。"))
    this.article(t("1.2.1 · 2026-10-29"), t("支持将图片或文件拖入当前聊天作为附件。设置新增实验室，小程序默认关闭，可按需开启，关闭后保留已有数据。修复旧版小程序预览记录导致会话无法加载的问题。"))
    this.article(t("1.2.0 · 2026-10-28"), t("新增并行会话、本地小程序与数据保存、后台完成通知和系统文档分享，单条消息最多 10 个附件。默认开启必应搜索，优化搜索设置并增加 QQ 社区入口。支持全屏预览与实际页面验证；改善工具响应和大内容处理，修复后台预览误超时、分享后聊天遮挡及配置兼容问题。"))
    this.article(t("1.1.1 · 2026-10-28"), t("新增网络传输期间的后台保活与评价邀请。预览支持原生浏览器验证和全屏查看；优化工具执行响应与大内容处理。修复后台预览校验误超时，返回前台后继续发布。"))
    this.article(t('1.1.0 · 2026-10-26'), t('新增平板工作台、反馈与建议、存储空间管理及无需搜索密钥的内置必应搜索，支持 HarmonyOS 6（API 20）。已启用的工具直接提供给模型，交互预览在最终回复中展示。修复必应移动页面无法提取搜索结果的问题，并优化平板公告宽度。'))
    this.article(t('1.0.6 · 2026-10-24'), t('修复 Release 版本画板无法打开的问题。仅发送图片、附件或会话引用时保留空正文，不自动补充提示语；纯图片请求不附带空文本块，并避免空正文触发标题生成。'))
    this.article(t('1.0.5 · 2026-10-23'), t('新增桌面服务卡片和原生 Gemini API。统一分享会话入口，可选择消息、预览图片后保存或分享，仅保留正文与 AI 声明。优化在线公告、新对话操作，移除固定的 Skill 数量限制，并增加仅供 Debug 模拟器使用的隐私调试流程。'))
    this.article(t('1.0.4 · 2026-10-23'), t('优化模型请求的前缀复用，提高缓存命中机会。接入华为托管隐私政策与系统隐私弹窗，同意后进入应用，拒绝后退出；关于页支持查看政策及撤回授权，保留已有会话与设置。'))
    this.article(t('1.0.3 · 2026-10-21'), t('聊天底部提示更新为“AI生成内容可能有误，请仔细鉴别。”，同步帮助演示、对话图片导出、英文翻译和相关文档引用。'))
    this.article(t('1.0.2 · 2026-10-21'), t('新增 Tiny 首次使用引导与三页作品示例，优化模型配置时的键盘避让和吉祥物动效。接入华为账号登录，支持项目共享文件夹、Markdown 图片预览和带 AI 标识的对话图片导出。新增用量贡献热力图与上下文分段统计，修复共享工作区备份恢复、工具结果保留及流式回复稳定性问题。'))
    this.article(t('1.0.1 · 2026-10-18'), t('移除图片生成设置、工具开关与执行接口，保留图片输入、图片理解和历史图片查看。自定义工具调整为 12 项能力，兼容旧版图片模型与工具禁用配置。'))
    this.article(t('1.0.0 · 2026-10-18'), t('首个大版本：原生聊天、项目共享工作区、工具编排与团队协作、Skills、MCP、长期记忆和备份集中在手机中。支持连接自己的模型服务，继续保留已有对话与配置。'))
    this.article(t('工具更精简'), t('初始工具精简为读取、写入、编辑、编排和工具检索；使用 BM25 检索按需加载其他能力。复杂参数使用原生对象和数组，文件编辑支持批量替换，沿用工作区边界、权限与执行确认。'))
    this.article(t('聊天与设置焕新'), t('流式文字渐显，思考和工具调用独立折叠，消息操作集中为图标。发送消息后收起键盘，输入时显示团队模式；设置使用独立子页，统一图标与间距，改善深色启动页与光感材质的可读性。'))
    this.article(t('用量与稳定性'), t('上下文详情展示整个会话的累计用量，每轮仍保留独立统计。改进长回复滚动和预览加载，保留工具执行保护、完整调用记录与错误提示。'))
    this.article(t('0.1.6 测试版 · 2026-10-09'), t('新增工具编排，可组合文件、网页与 MCP 工具，统一汇总结果；展开工具回执可查看各子调用的参数、状态和结果，支持停止与错误恢复。'))
    this.article(t('上下文用量明细'), t('点击输入框旁的上下文圆圈，可展开查看系统提示、工具定义、用户输入、助手消息、工具结果、摘要、附件与协议开销。分类为本地估算，模型实际返回的请求及本轮用量单独显示。'))
    this.article(t('0.1.5 测试版 · 2026-10-07'), t('新增聊天底部的 AI 提示、使用帮助与关于 Tinybot，可查看更新说明、公告和首次使用指引。评分和评论直接打开系统评价弹窗；服务列表新增品牌 Logo，并修复切换明暗主题时状态栏文字颜色滞后的问题。'))
    this.article(t('备份与恢复'), t('再次备份覆盖最新云备份，也可确认后删除指定备份。恢复保留本机密钥与配置；新增模型服务可恢复加密的 API Key，旧备份和 MCP 服务仍需重新配置密钥。'))
    this.article(t('0.1.4 测试版 · 2026-10-05'), t('新增系统语音转文字和华为云空间手动备份与恢复；改进会话滑动删除的回弹体验，修复长思考流式传输和 Responses 推理内容显示问题。'))
  }

  build() {
    if (this.page === 'feedback') {
      FeedbackPanel({ onClose: this.onClose })
    } else if (this.page === 'developer') {
      DeveloperPanel({ onDisabled: () => this.onOpen('about') })
    } else if (this.page === 'licenses') {
      thirdPartyLicensesPanel({ appearance: this.appearance })
    } else if (this.page === 'terms') {
      LegalDocumentPanel()
    } else {
      Scroll() {
        Column({ space: Space.md }) {
          if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'support-error' }) }
          if (this.page === 'help') {
            this.help()
          } else if (this.page === 'updates') {
            this.updates()
          } else if (this.page === 'announcements') {
            if (!this.announcementService.configured) {
              this.article(t('公告'), t('公告暂未开放。'))
            } else if (this.announcementService.loading) {
              ShuffleLoader({ diameter: 32, label: t('等待中') }).transition(Motion.loadingExit)
            } else if (this.announcementService.error) {
              noticeBanner({ appearance: this.appearance, text: this.announcementService.error, compId: 'announcement-error' })
            } else if (this.announcementService.current) {
              GroupCard() {
                Column({ space: Space.md }) {
                  Text(this.announcementService.current.title).fontFamily(this.appearance.fontFamily)
                    .fontSize(Font.title).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary')).width('100%')
                  MarkdownView({ content: this.announcementService.current.body, fontSize: Font.body })
                }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg).transition(Motion.contentEnter)
              }
            } else {
              this.article(t('暂无公告'), t('有新的公告时，会显示在这里。'))
            }
          } else {
            this.about()
          }
        }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.md, bottom: Space.xl }).attributeModifier(PageStyles.reading)
      }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
    }
  }
}

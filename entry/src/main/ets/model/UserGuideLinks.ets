import { SettingsSearchItem, GUIDE_SETTINGS } from './SettingsSearch';

export interface GuideLink { title: string; url: string; }

// These IDs are persisted in conversation Markdown. They are independent of route names.
const FEATURES: Record<string, string> = {
  'workspace': '工作区文件', 'boards': '生活看板', 'history-search': '搜索对话',
  'import-deepseek': '导入 DeepSeek 会话', 'new-project': '新建项目', 'tool-scope': '工具范围',
  'share-chat': '分享会话', 'branches': '分支关系', 'browser': '打开应用内浏览器',
  'settings-search': '搜索设置', 'providers': '模型与服务', 'projects': '会话列表中的项目', 'shortcuts': '键盘快捷键'
};

// A page default is used only for guides devoted to one destination.
export const GUIDE_SECTIONS: Record<string, string> = {
  'guide/annotations.md#给文件和网页加批注': 'workspace browser',
  'guide/annotations.md#给 Word、Excel 或 PowerPoint 提意见': 'workspace',
  'guide/annotations.md#给浏览器里正在看的网页加批注': 'browser',
  'guide/chat.md#导入 DeepSeek 会话': 'import-deepseek',
  'guide/chat.md#搜索、置顶、归档与删除': 'history-search',
  'guide/chat.md#并行会话与完成通知': 'history-search',
  'guide/chat.md#改写、重新生成与分支': 'branches',
  'guide/chat.md#生成与编辑图片': 'open-image-generation',
  'guide/chat.md#记忆': 'auto-memory open-memory open-user-document',
  'guide/chat.md#分享会话': 'share-chat',
  'guide/chat.md#自动标题': 'model-title',
  'guide/chat.md#上下文压缩': 'auto-compact capability-context',
  'guide/chat.md#团队协作': 'model-team-worker tool-scope',
  'guide/files.md': 'workspace',
  'guide/linux.md': 'open-sandbox-management workspace',
  'guide/files.md#写入规则': 'read-only workspace',
  'guide/files.md#已下线的小程序': '',
  'guide/cloud-backup.md': 'open-backup',
  'guide/cloud-backup.md#配置云备份': 'open-backup webdav-backup-settings',
  'guide/cloud-backup.md#设备间传输': 'open-backup',
  'guide/connections.md#连接邮箱和 MCP 服务': 'open-mail-settings open-mcp',
  'guide/connections.md#让助手查看邮箱': 'open-mail-settings tool-scope',
  'guide/connections.md#把 MCP 工具接进聊天': 'open-mcp tool-scope',
  'guide/life-boards.md': 'boards',
  'guide/projects.md#创建与编辑': 'new-project',
  'guide/projects.md#项目解决什么问题': 'projects new-project',
  'guide/projects.md#项目文件入口': 'workspace',
  'guide/projects.md#共享工作区': 'workspace',
  'guide/projects.md#项目共享文件夹': 'projects new-project',
  'guide/projects.md#把 WebDAV 文件夹放进项目': 'projects webdav-backup-settings',
  'guide/models.md#服务与预设': 'providers add-provider open-model-settings',
  'guide/models.md#自定义端点与模型发现': 'add-provider',
  'guide/models.md#图片生成服务': 'open-image-generation',
  'guide/models.md#查询模型服务余额': 'providers',
  'guide/models.md#密钥与凭据': 'providers',
  'guide/privacy.md#密钥与凭据': 'providers',
  'guide/models.md#上下文预算': 'capability-context',
  'guide/models.md#上下文统计与压缩': 'auto-compact open-usage',
  'guide/models.md#常见配置示例': 'add-provider open-model-settings',
  'guide/settings.md#忘了设置在哪': 'settings-search history-search',
  'guide/settings.md#给这段对话选择工具': 'tool-scope read-only',
  'guide/settings.md#设置分组': 'settings-search',
  'guide/settings.md#华为账号': 'open-huawei-account',
  'guide/settings.md#搜索服务': 'open-search-settings web-enabled',
  'guide/settings.md#腾讯 ima 知识库': 'configure-ima-knowledge-base',
  'guide/settings.md#外观': 'open-appearance appearance-mode appearance-font',
  'guide/settings.md#语言': 'open-language',
  'guide/settings.md#用量账本': 'open-usage',
  'guide/settings.md#存储空间': 'open-storage',
  'guide/settings.md#关于与帮助': 'open-help open-about open-release-notes',
  'guide/settings.md#反馈与建议': 'about-feedback',
  'guide/settings.md#开发者诊断入口': 'open-about',
  'guide/privacy.md#本机数据': 'open-storage',
  'guide/privacy.md#华为账号与 OpenID': 'open-huawei-account',
  'guide/privacy.md#反馈身份与内容': 'about-feedback',
  'guide/privacy.md#日志与诊断': 'about-diagnostic-logs',
  'guide/privacy.md#导出与分享': 'share-chat open-backup',
  'guide/privacy.md#系统隐私托管与本地用户协议': 'user-agreement privacy-policy',
  'guide/web-and-skills.md#网页读取': 'web-enabled tool-scope',
  'guide/web-and-skills.md#应用内浏览器': 'browser browser-enabled',
  'guide/web-and-skills.md#联网搜索': 'open-search-settings web-enabled',
  'guide/web-and-skills.md#Skills': 'open-skills',
  'guide/teams.md#权限范围': 'tool-scope read-only',
  'guide/teams.md#招募与调度': 'model-team-worker',
  'guide/desktop.md#输入框补全与快捷键': 'shortcuts',
  'guide/troubleshooting.md#鉴权失败': 'providers',
  'guide/troubleshooting.md#模型不支持工具调用': 'open-model-settings',
  'guide/troubleshooting.md#工作区目录丢失': 'workspace',
  'guide/troubleshooting.md#文件权限被拒': 'read-only tool-scope',
  'guide/troubleshooting.md#图片生成失败': 'open-image-generation',
  'guide/troubleshooting.md#浏览器检查失败': 'browser-enabled',
  'guide/troubleshooting.md#账号状态不一致': 'open-huawei-account',
  'guide/troubleshooting.md#备份恢复失败': 'open-backup',
  'guide/troubleshooting.md#已经配置了，聊天里还是用不了': 'tool-scope',
  'getting-started/first-chat.md#选择模型服务': 'add-provider',
  'getting-started/first-chat.md#回答保存在哪里': 'workspace save-summary',
  'getting-started/install.md#数据存放位置': 'open-storage open-backup'
};

export function guideLinkId(url: string): string {
  const match = /^tinybot:\/\/go\/([a-z][a-z0-9-]*)$/.exec(url);
  if (!match) { return ''; }
  const id = match[1];
  return typeof FEATURES[id] === 'string' || GUIDE_SETTINGS.some((item) => item.id === id) ? id : '';
}

export function passageLinks(path: string, heading: string, content: string, query: string): GuideLink[] {
  const settings = GUIDE_SETTINGS;
  const needle = query.toLowerCase(), body = content.toLowerCase();
  // Prefer an exact setting requested by name when the retrieved passage actually mentions it.
  const ids = settings.filter((item: SettingsSearchItem) => needle.includes(item.title.toLowerCase()) &&
    body.includes(item.title.toLowerCase())).map((item: SettingsSearchItem) => item.id);
  const section = GUIDE_SECTIONS[path + '#' + heading] ?? GUIDE_SECTIONS[path] ?? '';
  const links: GuideLink[] = [];
  for (const id of ids.concat(section.split(' '))) {
    if (!id) { continue; }
    const item = settings.find((setting) => setting.id === id);
    // Some search aliases lead to the same parent page. Name the actual landing page.
    const parent = item?.group && item.route ? settings.find((entry) => entry.title === item.group &&
      entry.route === item.route && entry.param === item.param) : undefined;
    const url = 'tinybot://go/' + (parent?.id || id);
    const title = parent?.title || item?.title || FEATURES[id];
    if (title && !links.some((link: GuideLink) => link.url === url)) { links.push({ title: title, url: url }); }
  }
  return links;
}

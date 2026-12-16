export const LINUX_LANGUAGES: string[] = ['shell', 'python', 'javascript', 'tsx'];

export function linuxFileLanguage(path: string): string {
  if (/\.py$/i.test(path)) { return 'python'; }
  if (/\.sh$/i.test(path)) { return 'shell'; }
  if (/\.[cm]?js$/i.test(path)) { return 'javascript'; }
  if (/\.(tsx?|jsx)$/i.test(path)) { return 'tsx'; }
  return '';
}

export function linuxExtension(language: string): string {
  if (language === 'python') { return '.py'; }
  if (language === 'javascript') { return '.js'; }
  if (language === 'tsx') { return '.tsx'; }
  return '.sh';
}

export function linuxLanguageLabel(language?: string): string {
  if (language === 'python') { return 'Python'; }
  if (language === 'javascript') { return 'Node.js'; }
  if (language === 'tsx') { return 'TSX'; }
  return 'Shell';
}

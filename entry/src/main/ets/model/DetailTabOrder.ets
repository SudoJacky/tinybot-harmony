export interface DetailTabContent {
  files: boolean;
  preview: boolean;
  browser: boolean;
  sideChat: (tab: string) => boolean;
}

export interface DetailTabClose {
  tabs: string[];
  active: string;
  empty: boolean;
}

// Content can be hidden while another conversation is selected. Its order slot survives.
export class DetailTabOrder {
  private readonly tabs: string[];
  private readonly active: string;
  private readonly content: DetailTabContent;

  constructor(tabs: string[], active: string, content: DetailTabContent) {
    this.tabs = tabs;
    this.active = active;
    this.content = content;
  }

  present(tab: string): boolean {
    if (tab === 'linux') { return true; }
    if (tab === 'files') { return this.content.files; }
    if (tab === 'preview') { return this.content.preview; }
    if (tab === 'browser') { return this.content.browser; }
    return tab.startsWith('side:') && this.content.sideChat(tab);
  }

  available(): string[] { return this.tabs.filter(tab => this.present(tab)); }
  canSelect(tab: string): boolean { return this.tabs.includes(tab) && this.present(tab); }
  current(): string {
    return this.canSelect(this.active) ? this.active : this.tabs.find(tab => this.present(tab)) || '';
  }

  static open(tabs: string[], tab: string): string[] { return tabs.includes(tab) ? tabs : tabs.concat(tab); }

  close(tab: string, desktop: boolean): DetailTabClose {
    const position = this.tabs.indexOf(tab);
    let first = '', left = '', right = '';
    const tabs = this.tabs.filter((item, index) => {
      if (item === tab) { return false; }
      if (this.present(item)) {
        if (!first) { first = item; }
        if (index < position) { left = item; }
        else if (!right) { right = item; }
      }
      return true;
    });
    const next = desktop ? right || left : first;
    return { tabs: tabs, active: this.active === tab ? next : this.active, empty: !first };
  }
}

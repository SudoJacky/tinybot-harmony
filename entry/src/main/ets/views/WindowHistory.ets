import { IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

// Keep only conversation IDs for this window. A normal selection after going
// back starts a new branch, and deleted conversations are skipped.
@Component
export struct WindowHistory {
  @ObjectLink app: ChatViewModel;
  @Prop @Watch('visited') threadId: string = '';
  @Prop disabled: boolean = false;
  onOpen: (id: string) => Promise<void> = async () => {};
  private visits: string[] = [];
  @State private cursor: number = -1;
  private target: number = -1;

  aboutToAppear(): void { this.visited(); }

  private visited(): void {
    if (!this.threadId || this.visits[this.cursor] === this.threadId) { return; }
    if (this.visits[this.target] === this.threadId) {
      this.cursor = this.target;
    } else {
      this.visits = this.visits.slice(0, this.cursor + 1).concat(this.threadId).slice(-100);
      this.cursor = this.visits.length - 1;
    }
    this.target = -1;
  }

  private nextVisit(step: number): number {
    for (let i = this.cursor + step; i >= 0 && i < this.visits.length; i += step) {
      if (this.visits[i] !== this.threadId && this.app.threads.some(thread => thread.id === this.visits[i])) { return i; }
    }
    return -1;
  }

  private async move(step: number): Promise<void> {
    const index = this.nextVisit(step);
    if (index < 0 || this.target >= 0 || this.disabled) { return; }
    this.target = index;
    try { await this.onOpen(this.visits[index]); }
    finally {
      if (this.app.active.id !== this.visits[index]) { this.target = -1; }
    }
  }

  build() {
    Row() {
      IconButton({ chevron: 'left', compId: 'window-back', label: t('后退'), diameter: 34,
        fill: $r('app.color.page_background'), tint: $r('app.color.text_secondary'),
        disabled: this.disabled || this.nextVisit(-1) < 0, onTap: () => this.move(-1) })
      IconButton({ chevron: 'right', compId: 'window-forward', label: t('前进'), diameter: 34,
        fill: $r('app.color.page_background'), tint: $r('app.color.text_secondary'),
        disabled: this.disabled || this.nextVisit(1) < 0, onTap: () => this.move(1) })
    }
  }
}

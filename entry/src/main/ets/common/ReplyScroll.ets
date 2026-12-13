// Programmatic jumps, layout corrections and spring rebound must not turn off following.
export class ReplyScroll {
  static userInput(source: ScrollSource): boolean {
    return source === ScrollSource.DRAG || source === ScrollSource.FLING ||
      source === ScrollSource.OTHER_USER_INPUT || source === ScrollSource.SCROLL_BAR ||
      source === ScrollSource.SCROLL_BAR_FLING;
  }

  static toEnd(scroller: Scroller, growth: number, animate: boolean): void {
    // Ease a line wrap over a few frames, but never chase large replacements or keyboard resizes.
    const smooth = animate && growth > 0 && growth <= 96;
    scroller.scrollEdge(Edge.Bottom, smooth ? { velocity: Math.max(360, growth * 12) } : undefined);
  }
}

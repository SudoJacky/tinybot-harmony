// Logical window units, shared by phone, split-screen and tablet surfaces.
export class AdaptiveUi {
  static readonly formWidth: number = 640;
  static readonly readingWidth: number = 680;
  static readonly choiceWidth: number = 480;
  static readonly skillWidth: number = 980;
  // Normal pages already end above the gesture inset. Edge-to-edge sheets include it.
  static bottomControlPadding(inset: number, spacing: number, edgeToEdge: boolean = false): number {
    return edgeToEdge ? Math.max(28, inset + spacing) : Math.max(spacing, 28 - inset);
  }
  static compactComposer(width: number): boolean { return width > 0 && width < 520; }
}

import { OfficeLayoutReview, OfficeReviewRequest } from '../services/OfficeLayoutReview';
import { Attachment } from '../model/Productivity';
import { OfficePreview } from './OfficePreview';

@Component
export struct OfficeReviewHost {
  @State private requests: OfficeReviewRequest[] = [];
  private unsubscribe?: () => void;

  aboutToAppear(): void {
    this.unsubscribe = OfficeLayoutReview.subscribe((requests) => { this.requests = requests; });
  }
  aboutToDisappear(): void { this.unsubscribe?.(); }

  build() {
    Column() {
      ForEach(this.requests, (request: OfficeReviewRequest) => {
        OfficePreview({ source: { path: '', threadId: '', format: 'pptx', version: '', encoded: request.encoded },
          captureSlide: request.slide,
          onReview: (result: string, error?: Error) => OfficeLayoutReview.complete(request.id, { report: result }, error),
          onSlideCapture: (image: Attachment) => OfficeLayoutReview.complete(request.id, { image: image }) })
      }, (request: OfficeReviewRequest) => String(request.id))
    }.width('100%').height(this.requests[0]?.slide !== undefined ? 480 : this.requests.length ? 120 : 0)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }
}

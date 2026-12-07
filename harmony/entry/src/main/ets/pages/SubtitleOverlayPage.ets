import { uiMaterial } from '@kit.ArkUI';
import { FloatingSubtitleController } from '../overlay/FloatingSubtitleController';
import { OverlayStorageKeys } from '../overlay/OverlaySharedState';

@Entry
@Component
struct SubtitleOverlayPage {
  @StorageProp(OverlayStorageKeys.INPUT_TEXT) @Watch('onInputChanged') inputText: string = '';
  @StorageProp(OverlayStorageKeys.OUTPUT_TEXT) @Watch('onOutputChanged') outputText: string = '';
  @StorageProp(OverlayStorageKeys.BILINGUAL) bilingual: boolean = false;
  @StorageProp(OverlayStorageKeys.FONT_SIZE_FP) fontSizeFp: number = 18;
  @StorageProp(OverlayStorageKeys.BG_ALPHA) bgAlpha: number = 0.65;
  @StorageProp(OverlayStorageKeys.IMMERSIVE_GLASS) immersiveGlass: boolean = true;
  @StorageProp(OverlayStorageKeys.LOCKED) locked: boolean = false;
  @StorageProp(OverlayStorageKeys.CONTROLS_VISIBLE) controlsVisible: boolean = true;

  private readonly inputScroller: Scroller = new Scroller();
  private readonly outputScroller: Scroller = new Scroller();
  private readonly arcSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly arcContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.arcSettings);
  private readonly controller: FloatingSubtitleController = FloatingSubtitleController.getInstance();

  private moveStartDisplayX: number = 0;
  private moveStartDisplayY: number = 0;
  private resizeStartDisplayX: number = 0;
  private resizeStartDisplayY: number = 0;

  private lastInputLen: number = 0;
  private lastOutputLen: number = 0;

  private onInputChanged(): void {
    const nextLen = this.inputText.length;
    if (nextLen === 0) {
      this.lastInputLen = 0;
      this.inputScroller.scrollEdge(Edge.Top);
      return;
    }
    if (nextLen !== this.lastInputLen) {
      const wasReset = nextLen < 24 && this.lastInputLen > 80;
      this.lastInputLen = nextLen;
      setTimeout(() => {
        this.inputScroller.scrollEdge(wasReset ? Edge.Top : Edge.Bottom);
      }, 16);
    }
  }

  private onOutputChanged(): void {
    const nextLen = this.outputText.length;
    if (nextLen === 0) {
      this.lastOutputLen = 0;
      this.outputScroller.scrollEdge(Edge.Top);
      return;
    }
    if (nextLen !== this.lastOutputLen) {
      const wasReset = nextLen < 24 && this.lastOutputLen > 80;
      this.lastOutputLen = nextLen;
      setTimeout(() => {
        this.outputScroller.scrollEdge(wasReset ? Edge.Top : Edge.Bottom);
      }, 16);
    }
  }

  private backdropColor(): string {
    const clamped = Math.max(0, Math.min(1.0, this.bgAlpha));
    // At 100% opacity render truly solid without glass dimming.
    const useGlass = this.immersiveGlass && clamped < 0.995;
    const effective = useGlass ? clamped * 0.82 : clamped;
    return `rgba(10, 12, 18, ${effective.toFixed(3)})`;
  }

  private computeBorderColor(): string {
    if (this.bgAlpha < 0.08 && !this.immersiveGlass) {
      return 'rgba(255, 255, 255, 0.0)';
    }
    const useGlass = this.immersiveGlass && this.bgAlpha < 0.995;
    return useGlass ? 'rgba(255, 255, 255, 0.24)' : 'rgba(255, 255, 255, 0.10)';
  }

  private getOverlayImmersiveMaterial(): uiMaterial.Material | undefined {
    if (!this.immersiveGlass || this.bgAlpha < 0.05 || this.bgAlpha >= 0.995) {
      return undefined;
    }
    try {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        return new uiMaterial.ImmersiveMaterial({
          style: this.bgAlpha > 0.55 ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THIN,
          materialColor: this.backdropColor(),
          applyShadow: false,
          interactive: false
        });
      }
    } catch (_err) {
    }
    return undefined;
  }

  private fallbackBackdropBlur(): number {
    if (!this.immersiveGlass || this.bgAlpha < 0.05 || this.bgAlpha >= 0.995) {
      return 0;
    }
    try {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        return 0;
      }
    } catch (_err) {
    }
    return 24;
  }

  private drawCornerArc(): void {
    const ctx = this.arcContext;
    const w = ctx.width;
    const h = ctx.height;
    ctx.clearRect(0, 0, w, h);
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.72)';
    ctx.lineWidth = 2.2;
    ctx.lineCap = 'round';
    ctx.beginPath();
    // Quarter arc concentric with the 16vp corner radius
    ctx.arc(w - 14, h - 14, 9, 0, Math.PI * 0.5, false);
    ctx.stroke();
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        // ---- Top control strip: drag grabber + lock + close ----
        // While locked, reserve strip height invisibly so the floating unlock
        // padlock badge stays aligned and never overlaps the first caption line.
        if (this.controlsVisible || this.locked) {
          Stack({ alignContent: Alignment.Center }) {
            // Center drag pill
            Row()
              .width(38)
              .height(4)
              .borderRadius(2)
              .backgroundColor('rgba(255, 255, 255, 0.48)')

            // Right actions (lock + close) — identical 28vp circles matching OverlayUnlockPage
            Row({ space: 6 }) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.lock_open'))
                  .fontSize(14)
                  .fontColor(['rgba(255, 255, 255, 0.88)'])
              }
              .id('overlay_lock_btn')
              .width(28)
              .height(28)
              .backgroundColor('rgba(255, 255, 255, 0.12)')
              .onClick(() => {
                this.controller.requestLock();
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(13)
                  .fontColor(['rgba(255, 255, 255, 0.88)'])
              }
              .width(28)
              .height(28)
              .backgroundColor('rgba(255, 255, 255, 0.12)')
              .onClick(() => {
                this.controller.requestClose();
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.End)
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .height(28)
          .opacity(this.locked ? 0 : 1)
          .enabled(!this.locked)
          .gesture(
            PanGesture({ fingers: 1, distance: 1 })
              .onActionStart((event: GestureEvent) => {
                if (event.fingerList.length > 0) {
                  this.moveStartDisplayX = event.fingerList[0].displayX;
                  this.moveStartDisplayY = event.fingerList[0].displayY;
                }
                this.controller.beginMoveGesture();
              })
              .onActionUpdate((event: GestureEvent) => {
                if (event.fingerList.length > 0) {
                  const dx = event.fingerList[0].displayX - this.moveStartDisplayX;
                  const dy = event.fingerList[0].displayY - this.moveStartDisplayY;
                  this.controller.updateMoveGesture(dx, dy);
                }
              })
              .onActionEnd(() => {
                this.controller.endMoveGesture();
              })
              .onActionCancel(() => {
                this.controller.endMoveGesture();
              })
          )
          .transition(TransitionEffect.OPACITY.animation({ duration: 160 }))
        }

        // ---- Source pane (bilingual mode only) ----
        if (this.bilingual) {
          Scroll(this.inputScroller) {
            Text(this.inputText)
              .width('100%')
              .fontSize(Math.max(10, Math.round(this.fontSizeFp * 0.88)))
              .fontColor('rgba(255, 255, 255, 0.80)')
              .lineHeight(Math.round(this.fontSizeFp * 1.12))
              .textShadow({
                radius: this.bgAlpha < 0.35 ? 6 : 2,
                color: 'rgba(0, 0, 0, 0.72)',
                offsetX: 0,
                offsetY: 1
              })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.None)
          .align(Alignment.TopStart)

          Divider()
            .width('100%')
            .strokeWidth(0.8)
            .color('rgba(255, 255, 255, 0.28)')
            .margin({ top: 4, bottom: 4 })
        }

        // ---- Translation pane (always visible) ----
        Scroll(this.outputScroller) {
          Text(this.outputText.length > 0 ? this.outputText : '…')
            .width('100%')
            .fontSize(this.fontSizeFp)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .lineHeight(Math.round(this.fontSizeFp * 1.24))
            .textShadow({
              radius: this.bgAlpha < 0.35 ? 6 : 2,
              color: 'rgba(0, 0, 0, 0.78)',
              offsetX: 0,
              offsetY: 1
            })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .align(Alignment.TopStart)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 12, right: 12, top: 6, bottom: 10 })
      .gesture(
        TapGesture({ count: 1 })
          .onAction(() => {
            this.controller.onCaptionTapped();
          })
      )

      // ---- Bottom-right quarter-arc resize handle ----
      if (!this.locked) {
        Canvas(this.arcContext)
          .width(24)
          .height(24)
          .margin({ right: 2, bottom: 2 })
          .onReady(() => {
            this.drawCornerArc();
          })
          .gesture(
            PanGesture({ fingers: 1, distance: 1 })
              .onActionStart((event: GestureEvent) => {
                if (event.fingerList.length > 0) {
                  this.resizeStartDisplayX = event.fingerList[0].displayX;
                  this.resizeStartDisplayY = event.fingerList[0].displayY;
                }
                this.controller.beginResizeGesture();
              })
              .onActionUpdate((event: GestureEvent) => {
                if (event.fingerList.length > 0) {
                  const dx = event.fingerList[0].displayX - this.resizeStartDisplayX;
                  const dy = event.fingerList[0].displayY - this.resizeStartDisplayY;
                  this.controller.updateResizeGesture(dx, dy);
                }
              })
              .onActionEnd(() => {
                this.controller.endResizeGesture();
              })
              .onActionCancel(() => {
                this.controller.endResizeGesture();
              })
          )
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(16)
    .clip(true)
    .backgroundColor(this.backdropColor())
    .backdropBlur(this.fallbackBackdropBlur())
    .border({
      width: this.bgAlpha >= 0.05 || this.immersiveGlass ? 0.5 : 0,
      color: this.computeBorderColor()
    })
    .systemMaterial(this.getOverlayImmersiveMaterial())
  }
}

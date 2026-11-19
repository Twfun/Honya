const EMPTY_FACES: string[] = [
  '(･o･;)', '(・_・)', '(°ロ°)', '(・ω・)', '(｡•́︿•̀｡)', '(￣▽￣)',
  '(´･ω･`)', '(・ε・)', '(゜-゜)', '(・・?)', '(´・_・`)', '(｡•́‿•̀｡)',
  '(￣.￣)', '(´-ω-`)', '(╥﹏╥)', '(・∀・)', '(°ー°〃)', '(・_・;)',
  '(⌒_⌒;)', '(゜o゜)', '(´• ω •`)', '(・・;)', '(・×・)', '(｡･ω･｡)',
  '(¬_¬)', '(´ー`)', '(・へ・)', '(￣ω￣)', '(°-°)', '(´･_･`)',
  '(・–・)', '(o_o)', '(｡•ᴗ•｡)', '(´｡• ᵕ •｡`)', '(・.・;)', '(˘･_･˘)'
];

let lastFace: number = -1;

@Component
export struct EmptyStateFace {
  @Prop @Watch('chooseFace') visit: number = 0;
  @Prop textSize: number = 45;
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @State private face: string = EMPTY_FACES[0];

  aboutToAppear(): void { this.chooseFace(); }

  private chooseFace(): void {
    lastFace = (lastFace + 1 + Math.floor(Math.random() * (EMPTY_FACES.length - 1))) % EMPTY_FACES.length;
    this.face = EMPTY_FACES[lastFace];
  }

  build() {
    Text(this.face).fontSize(this.textSize).lineHeight(this.textSize + 10)
      .maxLines(1).minFontSize(28).maxFontSize(this.textSize)
      .textAlign(TextAlign.Center).fontColor(this.themeSubtext).accessibilityLevel('no')
  }
}

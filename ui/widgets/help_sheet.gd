class_name HelpSheet
extends RefCounted

## 「この画面の読み方」— what the open screen is showing and how to work it.
##
## Every screen here is dense on purpose: it is a window onto a society, and a
## society is a lot. What was missing was a legend. This is one per screen, in
## the same place on all of them, plus the three-step loop the whole game turns
## on — so that "what am I looking at?" and "what do I do?" each have an answer
## one tap away. The three are pages of one sheet, opened on the screen's own.

const LOOP := [
	{"glyph": &"sparkle", "title": "① 未来を告げる",
		"text": "「神の力」で神託を下す。「この家が王座に就く」「このギルドが天下を取る」——世界が自分で決めることを、先に言い当てる。"},
	{"glyph": &"sun", "title": "② 世を傾ける",
		"text": "神が触れられるのは鉱石・木材・収穫・魔物の四つの理と、七つの災厄と恵みだけ。それで人の世を告げた未来へ傾ける。"},
	{"glyph": &"scroll", "title": "③ 見届ける",
		"text": "時を進め、地図と年代記で成り行きを追う。当たれば神威が満ち、もっと大きく世を揺らせるようになる。"},
]

## What is on every screen, whichever is open.
const ALWAYS := [
	{"glyph": &"sparkle", "title": "✦ の数字と三つの点",
		"text": "神威（災厄を下す力）と、いま告げている神託の数。タップすると神の力へ。"},
	{"glyph": &"play", "title": "時の速さ",
		"text": "止める・一倍・二倍・四倍。大事件が起きると時は自動で止まる（設定で切れる）。"},
	{"glyph": &"crown", "title": "次の転機",
		"text": "右下のボタンを押すと、国の長の交代・新しい思想・大事件などが起きる季節まで一気に進み、そこで止まる。画面に触れればいつでも止まる。長押しすると、何が起きるまで進めるかを選べる。"},
	{"glyph": &"tree", "title": "来た道を戻る",
		"text": "見出しや名前を辿って別の画面へ移ると、上に「‹ 〜へ戻る」が出る。端末の戻るボタンでも、開いたものを閉じ、来た道を一つずつ戻れる。"},
	{"glyph": &"wheat", "title": "五つの棒",
		"text": "魔物・不満・収穫・鉱石・木材のいまの水準。矢印は増えているか減っているか。"},
	{"glyph": &"scroll", "title": "下の一行",
		"text": "いちばん新しい出来事。タップするとその出来事の主役へ飛ぶ。"},
	{"glyph": &"flame", "title": "タブの印",
		"text": "「事件」の赤い印は破局が近いしるし。「神の力」の金の印は、まだ未来を告げていないしるし。"},
]

const PAGES := {
	"map": {"title": "世界の読み方", "rows": [
		{"glyph": &"map", "title": "色分け",
			"text": "上のボタンで、土地を何で塗り分けるかを選ぶ。支配家・信仰・国・不満・産業・交易。下の凡例を押すとその色の地だけが浮かび、もう一度押すとその家・信仰・国の系譜へ飛ぶ。"},
		{"glyph": &"keep", "title": "町と領主",
			"text": "家並みは村、城は町、塔を抱く城は大きな都。印の大きさは人口、盾はその地を治める家の紋章。冠が載っているのが王都。町を押すと、領主と暮らしぶり、いま起きていることが開く。上の帯を押すか引き上げると、その地の出来事と、代々の領主を記した「土地の物語」まで読める。"},
		{"glyph": &"sun", "title": "この地に下す",
			"text": "町を開いて「この地に下す」を押すと、災厄と恵みをその地だけに下せる。神威は世界全体に下すときの六割ほど。同時に下せるのは二つまで。地の民と実りは変わるが、名のある者の命は狙えない。"},
		{"glyph": &"plague", "title": "丸い印と縁取り",
			"text": "神が災厄や恵みを下した地には、丸い印と色の縁取りが付く。印のまわりの輪が残りの長さ。画面の上の札にも、どこに何が、あと何年続くかが出る。"},
		{"glyph": &"flame", "title": "炎と枯れ地",
			"text": "町の炎は不満が高いしるし、赤い日照りの印は飢えているしるし。放っておくと蜂起や政変の火種になる。"},
		{"glyph": &"sparkle", "title": "光る輪",
			"text": "神託で名指しした家の領地。告げた未来の主役がどこにいるかの目印。"},
		{"glyph": &"cart", "title": "街道と荷車",
			"text": "町と町のあいだを麦・鉱石・木材が年に一度動く。道の太さと荷車の数は、その年の荷の多さ。黄は麦、青は鉱石、緑は木材。戦とひどい不満は道を閉ざし、魔物は荷を減らして、はびこれば道を断つ。途切れたところにその印が立つ。畑の乏しい町は、道が絶えると蓄えを食いつぶし、やがて飢える。"},
		{"glyph": &"mountain", "title": "風土と器",
			"text": "土地ごとに実りも鉱脈も違い、養える人の数（器）も決まっている。町を開くと「人口／器」と、何で生き、麦がどこから来るかが読める。収穫の理を下げると、まず麦を買って生きる町が苦しむ。"},
		{"glyph": &"swords", "title": "剣と赤い道",
			"text": "交差した剣は近ごろ戦いのあった町。赤い破線の道は戦の前線、紫の破線は国と国の境。国が割れると王都の冠も二つになる。"},
		{"glyph": &"unrest", "title": "兆しの帯",
			"text": "地図の上の一行は、いま起きそうなこと。押すとそれを見られる画面へ飛ぶ。横になぞると次へ、右端の数を押すとすべて並ぶ。"},
		{"glyph": &"play", "title": "操作",
			"text": "ドラッグで移動、ピンチで拡大。離れたら「全体」で世界全体に戻る。"},
	]},
	"chronicle": {"title": "年代記の読み方", "rows": [
		{"glyph": &"crown", "title": "転機",
			"text": "最初に開く頁。国の長の交代・戦・名家の断絶・新しい思想など、後の世を変えた出来事だけを札で並べる。同じ季節に続いて起きたことは、その札の下にまとめてある。"},
		{"glyph": &"split", "title": "ここに至るまで",
			"text": "札の右上から、その出来事の元になった古い出来事を辿れる。先代の治世、遺恨のもと、戦の始まり——古い順に並び、どれもタップするとその年の記事へ飛ぶ。"},
		{"glyph": &"scroll", "title": "すべて",
			"text": "貴族家と国・ギルド・信仰の記録を残らず。ありふれた誕生・婚姻・死没は、年ごとに「誕生3・婚姻2 ▾」の一行に畳んである。タップで開く。名前のある記事（›）をタップすると、その人や家の系譜へ。"},
		{"glyph": &"banner", "title": "絞り込み",
			"text": "二段目のボタンで種類を絞る（右へなぞると続きがある）。貴族に仕える側近家の記事は数が多いので「すべて」には混ぜず、「すべて」を開いて「側近家」を選ぶと読める。「家・氏で絞る」は一つの家、または一つの氏の記事だけを、畳まずに並べる。絶えた家の歴史も読める。"},
		{"glyph": &"beast", "title": "逸話",
			"text": "魔物・飢え・疫病・豊かさが訪れた地で、そこに居合わせた者が何をしたか。魔物を討つ、倉を開く、町を捨てる、橋を架ける。神が左右できるのは災いまでで、誰がどう応えるかはその人の気質が決める。"},
		{"glyph": &"bars", "title": "年表",
			"text": "全史を一枚に。国とそれを統べた家、戦、災厄、信仰、国是、偉人、貴族家が帯で並ぶ。左右になぞると年が動き、つまむと年だけが伸び縮みする。「今」は最近の三十年。帯をタップすると、何だったのかと、行き先が出る。"},
		{"glyph": &"people", "title": "年表の下のグラフ",
			"text": "人口・貴族家・不満・富・魔物・信仰の偏り（最も大きな信仰の割合）を、帯と同じ年の目盛りで描く。下の札で選び、グラフに触れるとその年の値が読める。赤い縦の筋は災厄、緑は恵みの年。斜線は、数がまだ記されていなかった頃。"},
		{"glyph": &"laurel", "title": "時代",
			"text": "五十年ごとの章。その半世紀が何の時代だったかに名前が付き、要点がまとめられる。章からその時代の転機だけを読める。"},
	]},
	"lineage": {"title": "系譜の読み方", "rows": [
		{"glyph": &"tree", "title": "五つの図",
			"text": "「組織」はギルド・派閥・国・信仰の分かれ方。「家」は貴族家の分家図。「人物」は血のつながり。「思想」は考え方の系譜。どれも最初のひとつまで辿れる。「偉人」は後の世に名を残した者の殿堂。"},
		{"glyph": &"scroll", "title": "選ぶと開く紙",
			"text": "人や家や国を選ぶと、下から紙が上がる。頭をつまんで引き上げると半分、さらに全部まで広がり、下へ引けば片づく。並ぶ顔は親・伴侶・子・きょうだい（家なら一族、国なら要職）で、タップすればその人へ。戻るボタンで来た道を戻れる。"},
		{"glyph": &"candle", "title": "伝",
			"text": "その人の生涯、その家の歴史を、世界の記録から数行にまとめたもの。生まれ、就いた座、争いと失脚、家族、最期。座に就かなかった人は一、二行。横の「経歴」は同じことを年ごとに並べる。"},
		{"glyph": &"seal", "title": "異名",
			"text": "座に就いた者の八人に一人ほどは「返り討ちの〇〇」のような名で呼ばれる。目立つことを最初に成したときに付き、以後変わらない。札では名前の上に金の字で出る。異名でも探せる。"},
		{"glyph": &"laurel", "title": "偉人",
			"text": "統治・武・信仰・富と技・変革・家門・思想の七つの分野。長く治めた・組織で活躍した、くらいでは載らない。多くは死後、成したことが続いたと分かってから列せられる。札の月桂冠が印。タップでその人の伝へ。"},
		{"glyph": &"scroll", "title": "思想",
			"text": "国のかたちとは別の、考え方そのものの系譜。世界の初めには無く、ある程度自由な国（合議・議会、血統や武によらない体制）か、長く安定した優れた治世から生まれる。以後はすべて既存の思想から、発展・分派・反動（反対する相手が親）・総合（二つを合わせる）・復興（廃れたものを蘇らせる）のどれかで生まれる。線の色が生まれ方、淡い札は廃れた思想、冠は今どこかの国是。国は思想を国是に掲げると、国の向きがその教えへ寄り、有力者の共感が広ければ正統性が増す。"},
		{"glyph": &"seal", "title": "色と紋",
			"text": "札の左端の色は生まれた家。同じ模様の紋章は同じ氏の家。暗く平らな札は、もう亡い人と絶えた家。人や家を選ぶと、源流までの線と子への線が金になる。"},
		{"glyph": &"people", "title": "顔",
			"text": "人の顔立ちは両親から受け継ぐ。鼻や顎、肌や髪の色は家の中を下り、隠れていた赤毛が孫に戻ることもある。円の地の色は生まれた家、衣の色は今の家。王は冠、王でない国の長は頭環、信仰の長は法冠、将と討伐団長は兜、国の要職は帽。亡き人は、いちばん高い座にあった頃の姿で描かれる。"},
		{"glyph": &"keep", "title": "氏（うじ）",
			"text": "建国の家々だけが氏を興す。その後に生まれた家はみな分かれ元の氏を名乗り、「ネシ氏コド家」「ネシ氏コド・名」と書かれる。宗家（氏を興した家）の者だけが「ネシ・名」。札では氏が名前の前に小さく出る。「家」の「氏」ボタンで一つの氏だけを描ける。"},
		{"glyph": &"people", "title": "縁者の図",
			"text": "「人物」に並ぶのは歴代の当主。人を長押しするか「この人の系図」を押すと、その人の親三代・きょうだい・おじおば・子と孫の図になる。「さらに遡る」で直系だけを四代ずつ遡り、やがて源流に着く。「家で見る」は一つの家の図で、「当主」は歴代の当主だけ、「家族も」は伴侶と子を添えて四代ずつ遡る。"},
		{"glyph": &"bars", "title": "家格の根拠",
			"text": "家を選んで「家格の根拠」を押すと、その家格が何でできているかが棒で出る（赤は足を引くもの）：現任の要職、歴任（摂政 三代 など）、家職、跡目家の順位、外戚、武功、氏の長者、所領、家の古さ、叙勲、そして汚点。合計が家格を決める。"},
		{"glyph": &"split", "title": "分かれた理由",
			"text": "家の「概要」に、なぜ本家から分かれたのかが当時の言葉で出る。「この家の家系図」でその家だけの図へ。"},
	]},
	"relations": {"title": "関係の読み方", "rows": [
		{"glyph": &"web", "title": "家と家の線",
			"text": "緑の線は友好、赤の線は反目。婚姻・信仰・争いの積み重ねで変わっていく。"},
		{"glyph": &"keep", "title": "大きな円と小さな円",
			"text": "大きな円は貴族家、そのまわりの小さな円は仕える側近家。側近家からの線の色は忠誠の厚さ。"},
		{"glyph": &"dagger", "title": "紫の破線（遺恨）",
			"text": "恨む家から恨まれる家へ、矢じり付きの破線。太いほど深い。家督争い・継承争いに敗れた、跡目の順位を越された、戦後に所領を与えられた、政争で陥れられた——原因の出来事ごとに生まれ、数十年かけて薄れる（当主が替わると少し薄れる）。家を選ぶと「遺恨：誰に・なぜ・いつから」が出る。"},
		{"glyph": &"play", "title": "操作",
			"text": "家をタップすると、その家の縁だけが明るくなる。ドラッグで移動、ピンチで拡大。"},
	]},
	"incidents": {"title": "事件の読み方", "rows": [
		{"glyph": &"swords", "title": "戦",
			"text": "体制が倒れるとき、旧体制を支える地方が多ければ（あるいは力ずくの交代なら）国は割れて内戦になる。棒は戦況（中央の線が開戦時）、その下に両陣営の力の内訳・疲弊・最近の戦い。終われば勝者が家・ギルド・信仰を裁く。"},
		{"glyph": &"dagger", "title": "政争",
			"text": "宮廷で家が家を陥れる、武力によらない争い。多くは遺恨から（とくに家督・継承争いの）。仕掛け→工作→決着と数季〜数年かけて進み、家格・役職・長との近さ・味方・議席・信仰・富・気質・評判・体制の性格・運で決まる。内訳は仕掛けた側から見た数字。負けた側は左遷（役職を解かれる）や降格（家職・跡目の順位・叙勲を失い、汚点が残る）、重ければ当主が隠居。露見すれば仕掛けた側が罰を受ける。どの結果でも遺恨は深まる。"},
		{"glyph": &"scroll", "title": "出来事の名",
			"text": "戦・政変・失脚・家督争いのうち、語り継がれるほどのものには、後の世の史家が付けた名がある。同じ土地や家で繰り返されれば第二次、第三次と数える。遺恨や偉人の事績も、この名で呼ばれる。"},
		{"glyph": &"split", "title": "因縁",
			"text": "二つの家のあいだに起きたことを、一つの筋として束ねたもの。いまも燃えている長い因縁ほど上。触れると、最初の争いから今日までを順に読める。「関係」の紫の破線に触れても開く。"},
		{"glyph": &"unrest", "title": "兆し",
			"text": "いま世界で起きそうなことの一覧。差し迫ったものほど上。矢印のあるものは、タップするとそれを見られる所へ飛ぶ。「国が割れかねない」は、いま体制が倒れれば内戦になるというしるし。"},
		{"glyph": &"flame", "title": "四つの破局",
			"text": "破門・暗殺・王都制圧・民衆蜂起。めったに起きないが、起きると世界が塗り替わる。棒は機運、その下は「まだ足りないもの」。"},
		{"glyph": &"sun", "title": "神の出番",
			"text": "足りないものを理と災厄で満たしてやれば、破局は近づく。逆に遠ざけることもできる。戦も同じ：飢え・魔物・鉱石は、どちらの陣営が何でできているかによって効き方が違う。"},
	]},
	"power": {"title": "勢力の読み方", "rows": [
		{"glyph": &"crown", "title": "いちばん上の札",
			"text": "いまの国のかたち。誰が長で、議場をどの派閥が占め、誰が体制に迫っているか。"},
		{"glyph": &"bars", "title": "順位と棒",
			"text": "力の強い順。棒の長さが力、折れ線はここ数十年の推移、▲▼は直近十年の伸び。"},
		{"glyph": &"sparkle", "title": "✦の印",
			"text": "神託で名指しした組織。"},
		{"glyph": &"scroll", "title": "国是",
			"text": "国の札の一行目に、その国が掲げる思想。新しい体制、議場を握った派閥の綱領、門人である長がきっかけで掲げられ、国の向きと合わなくなれば外される。"},
		{"glyph": &"seal", "title": "要職",
			"text": "国の札に、長以外の座（摂政・財務官・元帥・執政補佐・聖職顧問、戦時は総大将と参謀）と跡目家の順位が出る。座ごとに就ける家格の下限があり、同じ家から三代続けば家職（世襲）になる。摂政が家職になれば摂関政治。王家が絶えると跡目家が順位どおりに継ぐ。"},
		{"glyph": &"play", "title": "タップ",
			"text": "行を開くと「なぜ強いのか」の内訳が出る。そこに並ぶ理（鉱石・魔物…）が、神の動かせるところ。"},
	]},
	"god": {"title": "神の力の使い方", "rows": [
		{"glyph": &"sun", "title": "神託",
			"text": "三つの未来から一つを選んで告げる。★が多いほど難しく、神威も大きい。同時に三つまで。「理が届きやすい」は理と災厄だけでも導ける未来、「人しだい」は見守るしかない未来。期限は急・常・緩から選べ、短いほど多く授かる。"},
		{"glyph": &"seal", "title": "誓い",
			"text": "告げるだけなら、外れても失うものはない。誓えば先に神威を賭け、成就すれば倍を授かる。賭けた神威は、成っても外れても戻らない。ひとりでに成りやすい未来や、もう目前の未来は誓えない。"},
		{"glyph": &"rings", "title": "連なり",
			"text": "続けて成就させるたび、次の神威が15%ずつ増す（60%まで）。外れても連なりは残るが、誓いを破ると途切れる。"},
		{"glyph": &"bars", "title": "近さと時",
			"text": "札の二本の棒は、世がどこまで近づいたかと、残された年。矢印は近ごろ近づいているか遠ざかっているか。その下の札に触れると、効く理や災厄へ飛ぶ。"},
		{"glyph": &"wheat", "title": "世界の理",
			"text": "四つのつまみを左右になぞるか、－＋で動かす。白い線が平年。下に、上げ下げで力を増す組織が出る。告げた神託に効く理には、その印と向きが付く。"},
		{"glyph": &"flame", "title": "災厄と恵み",
			"text": "札に触れ、もう一度押すと下る。世界全体に及び、神威を費やす。神威は年に1ずつ150まで満ち、神託の分だけはその上に300まで積もる。"},
		{"glyph": &"scroll", "title": "預言書",
			"text": "決した神託の一覧。いつ告げ、神が何をし、世に何が起き、どう終わったかを読み返せる。"},
		{"glyph": &"laurel", "title": "史録",
			"text": "見届けた出来事の記録。どの世界で見たものも残る。"},
		{"glyph": &"map", "title": "世界の棚と符号",
			"text": "「世界の棚」には見てきた世界が並び、いつでも行き来できる。「世界の符号」は世界の始まりを写した短い文字で、新しい世界を興すときに入れると、同じ土地と同じ家々から始められる。その後の歴史までは写らない。"},
	]},
}


static func open(host: Control, tab: String, margins: Vector4 = Vector4.ZERO) -> Sheet:
	var page: Dictionary = PAGES.get(tab, PAGES["map"])
	var sheet := Sheet.open(host, page["title"], "", margins)
	var pills := HBoxContainer.new()
	pills.add_theme_constant_override("separation", 8)
	var pages: Array[Control] = []
	for entry: Array in [["この画面", page["rows"]], ["どの画面でも", ALWAYS], ["遊びの流れ", LOOP]]:
		var rows := VBoxContainer.new()
		rows.add_theme_constant_override("separation", 18)
		for row: Dictionary in entry[1]:
			rows.add_child(_row(row))
		sheet.body.add_child(rows)
		pages.append(rows)
		var pill := Button.new()
		pill.text = entry[0]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		pill.pressed.connect(_turn_to.bind(pages.size() - 1, pages, pills, sheet))
		pills.add_child(pill)
	# Above the scrolling part, where it stays however far down the reader is.
	sheet.pin(pills)
	_turn_to(0, pages, pills, sheet)
	return sheet


static func _turn_to(index: int, pages: Array[Control], pills: HBoxContainer, sheet: Sheet) -> void:
	for i in pages.size():
		pages[i].visible = i == index
		Palette.style_pill(pills.get_child(i), i == index)
	sheet.scroll_to_top()


static func _row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var icon := GlyphIcon.make(entry["glyph"], Palette.ACCENT, 32)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	icon.custom_minimum_size = Vector2(34, 34)
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	words.add_child(Palette.label(entry["title"], Palette.FONT_TITLE - 2, Palette.ACCENT))
	var text := Palette.label(entry["text"], Palette.FONT_BODY, Palette.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(text)
	return row

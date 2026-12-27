class_name HelpSheet
extends RefCounted

## 「この画面の読み方」— what the open screen is showing and how to work it.
##
## Every screen here is dense on purpose: it is a window onto a society, and a
## society is a lot. What was missing was a legend. This is one per screen, in
## the same place on all of them, plus the three-step loop the whole game turns
## on — so that "what am I looking at?" and "what do I do?" each have an answer
## one tap away. The three are pages of one sheet, opened on the screen's own.
## What this version added is a sheet of the same kind, opened from the title.
##
## A page is no longer than two screens, and a number in it is read from whatever
## decides it: one written out here is wrong the day somebody retunes the world.

const LOOP := [
	{"glyph": &"sparkle", "title": "一　未来を告げる",
		"text": "「神の力」で神託を下す。「この家が王座に就く」「このギルドが天下を取る」——世界が自分で決めることを、先に言い当てる。"},
	{"glyph": &"sun", "title": "二　世を傾ける",
		"text": "神が触れられるのは、鉱石・木材・収穫・魔物の四つの理と、災厄と恵みだけ。それで人の世を、告げた未来へ傾ける。"},
	{"glyph": &"scroll", "title": "三　見届ける",
		"text": "時を進め、地図と年代記で成り行きを追う。当たれば神威が満ち、もっと大きく世を揺らせるようになる。"},
	{"glyph": &"eye", "title": "ただ眺めてもいい",
		"text": "何も告げず、何も下さなくても、世は動く。家をひとつ見守って、その行く末を追うのも遊び方のひとつ。"},
]

## What is on every screen, whichever is open.
const ALWAYS := [
	{"glyph": &"sparkle", "title": "金の数字と点",
		"text": "神威（災厄を下す力）と、いま告げている神託の数。触れると神の力へ。"},
	{"glyph": &"play", "title": "時の速さ",
		"text": "左から、止める、並、速い、いちばん速い。大事件が起きると時は自動で止まる（史録と設定で切れる）。"},
	{"glyph": &"crown", "title": "次の転機",
		"text": "国の長の交代・新しい思想・大事件などが起きる季節まで一気に進み、そこで止まる。画面に触れればいつでも止まる。長く押すと、何が起きるまで進めるかを選べる。"},
	{"glyph": &"tree", "title": "来た道を戻る",
		"text": "見出しや名前を辿って移ると、上に「‹ 〜へ戻る」が出る。端末の戻るボタンでも、開いたものを閉じ、来た道を一つずつ戻れる。"},
	{"glyph": &"wheat", "title": "五つの棒",
		"text": "魔物・不満・収穫・鉱石・木材のいまの水準。矢印は増えているか減っているか。"},
	{"glyph": &"scroll", "title": "下の一行",
		"text": "いちばん新しい出来事。触れるとその主役へ飛ぶ。右端の紙の印を押すと、これまでの知らせ、見守る者、追憶が開く。"},
	{"glyph": &"flame", "title": "画面の名に付く印",
		"text": "「事件」の赤い印は破局が近いしるし。「神の力」の金の印は、まだ未来を告げていないしるし。"},
]


## What this version of the game brought, for somebody who knew the last one.
static func _new_here() -> Array[Dictionary]:
	return [
		{"glyph": &"cart", "title": "風土と街道",
			"text": "土地ごとに実りも鉱脈も違い、町は麦・鉱石・木材を送り合って生きる。戦や魔物が道を断てば、畑の乏しい町から飢える。"},
		{"glyph": &"sun", "title": "ひとつの地に下す",
			"text": "地図で町を開くと、災厄と恵みをその地だけに、少ない神威で下せる。"},
		{"glyph": &"seal", "title": "誓いの神託",
			"text": "神威を賭けて告げると、成ったときに多く授かる。続けて成せば連なりが伸び、破れば途切れる。"},
		{"glyph": &"eye", "title": "見守る・別れ",
			"text": "家や人に印を付けると、その知らせが届く。去るときは、生涯や治世を記した札が出る。"},
		{"glyph": &"beast", "title": "逸話",
			"text": "名のある魔物が現れ、討つ者、倉を開く者、町を捨てる者が出る。橋や堤には、築いた者の名が残る。"},
		{"glyph": &"split", "title": "出来事の名と因縁",
			"text": "戦や政争に史家が名を付け、家と家の争いは世代をまたぐ一つの筋として読める。"},
		{"glyph": &"candle", "title": "顔・伝・異名",
			"text": "人には親から継いだ顔があり、生涯は数行の伝になる。目立つことを成した者は異名で呼ばれる。"},
		{"glyph": &"bars", "title": "年表",
			"text": "全史を一枚の帯で見渡す。国・戦・災厄・信仰・偉人・貴族家を、同じ年の目盛りで。"},
		{"glyph": &"laurel", "title": "時代と世界の書",
			"text": "%d年ごとの章が物語として綴られ、列伝や系譜と合わせて一冊になる。文字のまま持ち出せる。" % EraBook.CHAPTER_YEARS},
		{"glyph": &"crown", "title": "次の転機まで",
			"text": "右下のボタンで、歴史が動く季節まで一気に進む。"},
		{"glyph": &"map", "title": "世界の棚",
			"text": "世界は%dつまで並べて置ける。広さと始まりを選び、「世界の符号」で同じ始まりを分け合える。" % SaveManager.SHELF_SLOTS},
	]


## 「神威は世界全体に下すときの六割ほど」, from the prices themselves.
static func _regional_price() -> String:
	var whole := 0.0
	var here := 0.0
	for id: StringName in Oracle.REGIONAL_COST:
		whole += float(Oracle.CALAMITY_COST.get(id, 0))
		here += float(Oracle.REGIONAL_COST[id])
	var tenths := clampi(roundi(here / maxf(1.0, whole) * 10.0), 1, 9)
	return ["一", "二", "三", "四", "五", "六", "七", "八", "九"][tenths - 1]


static func page(tab: String) -> Dictionary:
	match tab:
		"chronicle":
			return {"title": "年代記の読み方", "rows": _chronicle()}
		"lineage":
			return {"title": "系譜の読み方", "rows": _lineage()}
		"relations":
			return {"title": "関係の読み方", "rows": _relations()}
		"incidents":
			return {"title": "事件の読み方", "rows": _incidents()}
		"power":
			return {"title": "勢力の読み方", "rows": _power()}
		"god":
			return {"title": "神の力の使い方", "rows": _god()}
	return {"title": "世界の読み方", "rows": _map()}


static func _map() -> Array[Dictionary]:
	return [
		{"glyph": &"map", "title": "色分け",
			"text": "上のボタンで、土地を何で塗り分けるかを選ぶ。下の凡例を押すとその色の地だけが浮かび、もう一度押すとその家・信仰・国の系譜へ飛ぶ。"},
		{"glyph": &"keep", "title": "町",
			"text": "家並みは村、城は町、塔を抱く城は大きな都。盾は治める家の紋章、冠は国の都。まわりに散る山・木・波・草は、その地の風土。押すと領主と暮らしぶりが開き、引き上げるほど詳しくなる。"},
		{"glyph": &"unrest", "title": "上の一行",
			"text": "いま起きそうなこと——兆し。押すとそれを見られる画面へ飛び、横になぞると次へ、右端の数を押すとすべて並ぶ。"},
		{"glyph": &"eye", "title": "一行の端の印",
			"text": "赤や緑の印は、下した災厄と恵み。押すと、どこに何が、あと何年続くかが下りる。目は見守る者で、押すと顔と近況が下りる。縁が赤ければ、誰かに変事が迫っている。"},
		{"glyph": &"eye", "title": "見守る",
			"text": "家か人を%dつまで選んで印を付けると、誕生・婚姻・代替わり・争いが届き、治める地に輪が付く。系譜や関係で選ぶと開く紙の、頭にある目を押す。届く知らせが変わるだけで、助けにも妨げにもならない。" % Watchlist.MAX},
		{"glyph": &"flame", "title": "町のまわりの丸い印",
			"text": "炎は不満の高い町、交差した剣は近ごろの戦場、線で消した麦は飢え、橋や堤はその地に立つもの。輪の付いた印は神が下したもので、輪が残りの長さ。"},
		{"glyph": &"sparkle", "title": "名の前の印",
			"text": "目は見守る者の地。金の星は、神託で名指しした家の地。"},
		{"glyph": &"cart", "title": "街道と荷車",
			"text": "町のあいだを麦（黄）・鉱石（青）・木材（緑）が動く。道の太さと荷車の数が、去年の荷の多さ。戦・ひどい不満・はびこる魔物が道を断つと、そこに印が立つ。畑の乏しい町は、蓄えが尽きれば飢える。"},
		{"glyph": &"swords", "title": "赤い道と紫の道",
			"text": "赤い破線は戦の前線、紫の破線は国と国の境。国が割れると、冠も二つになる。"},
		{"glyph": &"sun", "title": "この地に下す",
			"text": "町を開いて日輪を押すと、災厄と恵みをその地だけに下せる。神威は世界全体に下すときの%s割ほど、同時に%dつまで。民と実りは変わるが、名のある者の命は狙えない。" % [
				_regional_price(), Oracle.MAX_REGIONAL]},
		{"glyph": &"play", "title": "動かし方",
			"text": "なぞって移動、つまんで拡大。離れたら「全体」で世界全体に戻る。"},
	]


static func _chronicle() -> Array[Dictionary]:
	return [
		{"glyph": &"crown", "title": "転機",
			"text": "最初に開く頁。国の長の交代・戦・名家の断絶・新しい思想など、後の世を変えた出来事だけを札で並べる。続いて起きたことは、その札の下にまとめてある。"},
		{"glyph": &"split", "title": "ここに至るまで",
			"text": "札の右上から、その元になった古い出来事を辿れる。先代の治世、遺恨のもと、戦の始まり——古い順に並び、触れるとその年の記事へ飛ぶ。"},
		{"glyph": &"scroll", "title": "すべて",
			"text": "貴族家と国・ギルド・信仰の記録を残らず。ありふれた誕生・婚姻・死没は年ごとに一行に畳んであり、触れると開く。"},
		{"glyph": &"banner", "title": "絞り込み",
			"text": "二段目のボタンで種類を絞る（右へなぞると続きがある）。「家・氏で絞る」は一つの家か氏の記事だけを、畳まずに並べる。絶えた家も選べる。"},
		{"glyph": &"beast", "title": "逸話",
			"text": "魔物・飢え・疫病・豊かさが訪れた地で、居合わせた者が何をしたか。神が左右できるのは災いまでで、どう応えるかはその人の気質が決める。"},
		{"glyph": &"bars", "title": "年表",
			"text": "国とそれを統べた家、戦、災厄、信仰、国是、偉人、貴族家が帯で並ぶ。なぞると年が動き、つまむと伸び縮みする。帯に触れると、何だったのかと行き先が出る。"},
		{"glyph": &"people", "title": "年表の下のグラフ",
			"text": "人口や富を、帯と同じ年の目盛りで描く。下の札で選び、グラフに触れるとその年の値が読める。赤い縦の筋は災厄、緑は恵みの年。"},
		{"glyph": &"laurel", "title": "時代",
			"text": "%d年ごとの章。誰が治め、何が倒れ、誰が興ったかが物語として綴られ、その時代に名が付く。章からその時代の転機だけを読める。" % EraBook.CHAPTER_YEARS},
		{"glyph": &"seal", "title": "世界の書",
			"text": "「時代」の一番上から開く、この世界の一冊。章に列伝・諸家の系譜・因縁・神の記録を合わせてある。開いているあいだ時は止まり、「写す」で文字のまま持ち出せる。"},
	]


static func _lineage() -> Array[Dictionary]:
	return [
		{"glyph": &"tree", "title": "五つの図",
			"text": "「組織」はギルド・派閥・国・信仰の分かれ方、「家」は分家、「人物」は血のつながり、「思想」は考え方の系譜。どれも最初のひとつまで辿れる。「偉人」は名を残した者の殿堂。"},
		{"glyph": &"scroll", "title": "選ぶと開く紙",
			"text": "人や家や国を選ぶと、下から紙が上がる。頭を引き上げると半分、さらに全部まで広がり、下へ引けば片づく。並ぶ顔は身内や要職で、触れるとその人へ。"},
		{"glyph": &"candle", "title": "伝・経歴・異名",
			"text": "「伝」は生涯や家の歴史を数行にまとめたもの、「経歴」は年ごとの記録。目立つことを成した者には「返り討ちの〇〇」のような異名が付き、それでも探せる。"},
		{"glyph": &"eye", "title": "見守る・別れ",
			"text": "紙の頭の目を押すと、その人や家を見守る。去るときには別れの札が出る。亡き人や絶えた家の紙では目が燭台になり、押すと札を読み返せる。"},
		{"glyph": &"people", "title": "縁者の図",
			"text": "「人物」に並ぶのは歴代の当主。人を長く押すと、その人の親・きょうだい・子と孫の図になる。「さらに遡る」で直系を源流まで遡り、「家で見る」で一つの家だけを描く。"},
		{"glyph": &"seal", "title": "色と紋",
			"text": "札の左端の色は生まれた家。同じ模様の紋章は同じ氏の家。暗い札は、もう亡い人と絶えた家。選ぶと、源流までの線と子への線が金になる。"},
		{"glyph": &"people", "title": "顔",
			"text": "顔立ちは両親から受け継ぎ、隠れた特徴が孫に戻ることもある。円の地の色は生まれた家、衣の色は今の家。冠は王、頭環は国の長、法冠は信仰の長、兜は将、帽は要職。"},
		{"glyph": &"keep", "title": "氏（うじ）",
			"text": "建国の家々だけが氏を興す。あとから生まれた家は、分かれ元の氏を名乗り「ネシ氏コド家」と書かれる。「氏」のボタンで一つの氏だけを描ける。"},
		{"glyph": &"bars", "title": "家格の根拠・遺恨",
			"text": "家の紙の「家格の根拠」に、その位が何でできているかが棒で出る（赤は足を引くもの）。「遺恨」の行に触れると、相手の家との因縁が開く。分かれた理由は「概要」にある。"},
		{"glyph": &"laurel", "title": "偉人",
			"text": "統治・武・信仰・富と技・変革・家門・思想の分野ごとに並ぶ。多くは死後、成したことが続いたと分かってから列せられる。"},
		{"glyph": &"scroll", "title": "思想",
			"text": "自由な国や優れた治世から生まれ、以後はすべて前の思想から分かれる。線の色が生まれ方、淡い札は廃れた思想、冠は今どこかの国是。国是は国の向きを変える。"},
	]


static func _relations() -> Array[Dictionary]:
	return [
		{"glyph": &"web", "title": "家と家の線",
			"text": "緑の線は友好、赤の線は反目。太いほど強い。婚姻・信仰・思想・争いの積み重ねで変わっていく。"},
		{"glyph": &"keep", "title": "大きな円と小さな円",
			"text": "大きな円は貴族家、そのまわりの小さな円は仕える側近家。側近家からの線は、忠誠が厚いほど緑、薄いほど赤い。冠の付いた家は、いま国の長を出している。"},
		{"glyph": &"dagger", "title": "紫の破線（遺恨）",
			"text": "恨む家から恨まれる家へ、矢じり付きの破線。太いほど深い。跡目に敗れた、所領を奪われた、政争で陥れられた——そうした出来事から生まれ、世代をかけて薄れる。触れると二つの家の因縁が開く。"},
		{"glyph": &"play", "title": "選ぶと開く紙",
			"text": "家に触れると、縁のある家だけが明るくなり、下から紙が上がる。「間柄」「婚姻」「遺恨」「因縁」のどの行も、触れるとその家や人へ進む。"},
		{"glyph": &"map", "title": "動かし方",
			"text": "なぞって移動、つまんで拡大。近づくほど多くの家に名と位が付く。何もない所に触れると全体に戻る。"},
	]


static func _incidents() -> Array[Dictionary]:
	return [
		{"glyph": &"unrest", "title": "いまと、これまで",
			"text": "上半分は、いま進んでいることと起きそうなこと。下半分は、終わった戦・政争・破局を新しい順に。札に触れると、その年の記事や両家の因縁へ進む。"},
		{"glyph": &"swords", "title": "戦",
			"text": "体制が倒れるとき、旧体制を支える地方が多ければ、国は割れて内戦になる。上の棒が戦況で、中央の細い線が開戦時。その下は両陣営の力の分け合い。終われば勝者が家やギルドを裁く。"},
		{"glyph": &"dagger", "title": "政争",
			"text": "宮廷で家が家を陥れる争い。仕掛け・工作・決着と、季節をかけて進む。棒は形勢で、淡い帯は運しだいで動くところ。負ければ降格や隠居、露見すれば仕掛けた側が罰を受ける。"},
		{"glyph": &"candle", "title": "兆し",
			"text": "いま世界で起きそうなことの一覧。差し迫ったものほど上。触れると、それを見られる所へ飛ぶ。"},
		{"glyph": &"flame", "title": "四つの破局",
			"text": "破門・暗殺・王都制圧・民衆蜂起。めったに起きないが、起きると世界が塗り替わる。棒は条件がどこまで揃ったかで、起きる確率ではない。揃っていても、国の性格や、前の破局から日が浅いことが妨げる場合がある。そのときは、そう書いてある。民の不満は、飢えや魔物、領主との信仰の違いのほか、国の威信が地に落ちても募る。暗殺は、忘れられない恨みのあるところに起き、恨みが深ければ静かな世でも起きる。"},
		{"glyph": &"split", "title": "因縁",
			"text": "二つの家のあいだに起きたことを、一つの筋として束ねたもの。いまも燃えている長い因縁ほど上に並び、触れると最初の争いから順に読める。"},
		{"glyph": &"scroll", "title": "出来事の名",
			"text": "語り継がれるほどの戦・政変・失脚には、後の世の史家が付けた名がある。同じ土地や家で繰り返されれば、第二次、第三次と数える。"},
		{"glyph": &"sun", "title": "神の出番",
			"text": "足りないものを理と災厄で満たしてやれば、破局は近づく。遠ざけることもできる。戦も同じで、飢え・魔物・鉱石の効き方は、陣営が何でできているかによって違う。"},
	]


static func _power() -> Array[Dictionary]:
	return [
		{"glyph": &"crown", "title": "国のかたち",
			"text": "国ごとの札。金の棒は正統性、その下の赤い棒は体制に迫る者が握る力。赤が金を大きく超えると、体制は倒れる。正統性は、迫る者がいるあいだ細り、長を出す家が諸家に疎まれても細る。低くなるほど民は荒れる。右の棒は議場の席を派閥ごとに塗り分けたもの。触れると国是・要職・跡目家まで読める。"},
		{"glyph": &"bars", "title": "順位と棒",
			"text": "行の色の長さが力、折れ線は近ごろの推移、矢印は伸び。「伸びている順」に並べ替えると、これから来る者が上に出る。左の数字は、並べ替えても力の順位のまま。"},
		{"glyph": &"play", "title": "行に触れる",
			"text": "なぜ強いのかが棒で開く。そこに並ぶ理（鉱石・魔物など）が、神の動かせるところ。下のボタンで系譜・関係・年代記・年表へ進める。"},
		{"glyph": &"seal", "title": "要職",
			"text": "長以外の座（摂政・財務官・元帥・執政補佐・聖職顧問、戦時は総大将と参謀）。座ごとに就ける家格の下限があり、同じ家から三代続けば家職（世襲）になる。家職は所領を失っても続き、家が絶えるか、政争に敗れるか、%d年のあいだ誰も就かずにいると失われる。摂政が家職になれば摂関政治。王家が絶えると、跡目家が順位どおりに継ぐ。" % int(Offices.RIGHT_LAPSES / SimConfig.TICKS_PER_YEAR)},
		{"glyph": &"scroll", "title": "国是",
			"text": "その国が掲げる思想。新しい体制や、議場を握った派閥、門人である長が掲げ、国の向きと合わなくなれば外される。"},
		{"glyph": &"keep", "title": "氏",
			"text": "同じ氏を名乗る家々の力を合わせたもの。触れると、いま残る家とその割合が出る。"},
		{"glyph": &"sparkle", "title": "金の星",
			"text": "神託で名指しした組織。"},
	]


static func _god() -> Array[Dictionary]:
	return [
		{"glyph": &"sun", "title": "神託",
			"text": "並んだ未来から一つを選んで告げる。星が多いほど難しく、神威も大きい。同時に%dつまで。「理が届きやすい」は理と災厄だけでも導ける未来、「人しだい」は見守るしかない未来。" % Oracle.MAX_ACTIVE},
		{"glyph": &"beast", "title": "その地の未来",
			"text": "討伐は里を荒らす魔物が討たれること、普請は名の付いた橋や堤や塔が建つこと、飢饉は飢えた町の領主が倉を開くか買い占めるかを告げる。立つかどうかは、その地の人が決める。その地に魔物を下せば討ち手はすぐに立つが、追い払うだけに終わることもある。石と材の乏しい町の普請は、鉱石と木材の理が助ける。元手の揃った町では、神にできることはない。満ち足りた町は、収穫の理を下げないかぎり飢えない。"},
		{"glyph": &"play", "title": "期限",
			"text": "急・常・緩から選ぶ。未来によっては選べない。急は多く授かるが、成る見込みは半ば以下に落ち、外れれば連なりも途切れる——短い期限はまことの賭けである。緩は当たりやすく、授かるものは少ない。"},
		{"glyph": &"seal", "title": "誓い",
			"text": "告げるだけなら、外れても失うものはない。誓えば先に神威を賭け、成就すれば倍を授かる。賭けた神威は、成っても外れても戻らない。理だけで成せてしまう未来や、もう目前の未来は誓えない。見込みが半ばを少し超えて初めて、誓いは引き合う。"},
		{"glyph": &"rings", "title": "連なり",
			"text": "続けて成就させるたび、次の神威が%d%%ずつ増す（%d%%まで）。常と緩は外れても連なりが残るが、急を外すか、誓いを破ると途切れる。" % [
				roundi(Oracle.CHAIN_BONUS * 100.0), roundi(Oracle.CHAIN_BONUS * Oracle.CHAIN_COUNTS * 100.0)]},
		{"glyph": &"bars", "title": "近さと時",
			"text": "札の二本の棒は、世がどこまで近づいたかと、残された年。矢印は近ごろ近づいているか遠ざかっているか。その下の札に触れると、効く理や災厄へ飛ぶ。"},
		{"glyph": &"wheat", "title": "世界の理",
			"text": "四つのつまみを左右になぞるか、左右のボタンで動かす。白い線が平年。下に、上げ下げで力を増す組織が出る。告げた神託に効く理には、その印と向きが付く。収穫は平年の内でも低く寄せれば、麦を買って生きる町から飢える。魔物は「多い」から獣が町へ下り、「跋扈」で長い街道と辺境の道を断つ。災いが去れば、古い国の荒れた町は二世代ほどで半ばまで戻る。"},
		{"glyph": &"flame", "title": "災厄と恵み",
			"text": "札に触れ、もう一度押すと下る。世界全体に及び、神威を費やす。神威は年に%sずつ%dまで満ち、神託の分だけはその上に%dまで積もる。一つの地にだけ下すなら、地図で町を開く。" % [
				str(Oracle.MIGHT_PER_YEAR).trim_suffix(".0"), int(Oracle.MAX_MIGHT), int(Oracle.OVERFLOW_MIGHT)]},
		{"glyph": &"scroll", "title": "預言書",
			"text": "決した神託の一覧。いつ告げ、神が何をし、世に何が起き、どう終わったかを読み返せる。"},
		{"glyph": &"laurel", "title": "史録",
			"text": "見届けた出来事の記録。どの世界で見たものも残る。"},
		{"glyph": &"map", "title": "世界の棚と符号",
			"text": "「世界の棚」には見てきた世界が並び、いつでも行き来できる。「世界の符号」は世界の始まりを写した短い文字で、新しい世界を興すときに入れると、同じ土地と同じ家々から始められる。"},
	]


static func open(host: Control, tab: String, margins: Vector4 = Vector4.ZERO) -> Sheet:
	var shown := page(tab)
	var sheet := Sheet.open(host, shown["title"], "", margins)
	var pages: Array[Control] = []
	for rows: Array in [shown["rows"], ALWAYS, LOOP]:
		var box := _rows(rows)
		pages.append(box)
		sheet.body.add_child(box)
	var tabs := PageTabs.make(["この画面", "どの画面でも", "遊びの流れ"])
	# Above the scrolling part, where it stays however far down the reader is.
	sheet.pin(tabs)
	var turn := func(index: int) -> void:
		for i in pages.size():
			pages[i].visible = i == index
		tabs.at = index
		sheet.scroll_to_top()
	tabs.picked.connect(turn)
	turn.call(0)
	return sheet


## 「この版で加わったこと」, opened from the title.
static func open_news(host: Control, margins: Vector4 = Vector4.ZERO) -> Sheet:
	var sheet := Sheet.open(host, "この版で加わったこと", "それぞれの読み方は、遊びながら上の「？」で確かめられる。", margins)
	sheet.body.add_child(_rows(_new_here()))
	return sheet


static func _rows(entries: Array) -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 14)
	for entry: Dictionary in entries:
		rows.add_child(_row(entry))
	return rows


static func _row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var icon := GlyphIcon.make(entry["glyph"], Palette.ACCENT, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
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

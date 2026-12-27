# Tam sürümün kilit dedektörü, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in tam sürümünün kilit dedektörü, 23 dilde; hızlı
sürümünkilerle ([`lock/`](https://github.com/cuneytinan/Mateless/tree/main/lock)) aynı diller, hız için
yazıldı. Her sürüm 1.100 ile 3.000 satır arası tek bir dosya ve yalnızca kendi dilinin standart
kütüphanesini kullanıyor. Hepsi adım adım aynı algoritma ve hepsi `positions.tsv`'deki 66.914 pozisyonda
Mateless'in tam sürümünün cevaplarını veriyor.

[English](README.md) · [Hızlı sürüm](https://github.com/cuneytinan/Mateless/blob/main/lock/README.tr.md)

**Hangisi?** Hızlı sürüm birkaç yüz satır, tahtada at, kale ya da vezir varken hemen dönüyor ve gerçek
oyunların kilitlerini buluyor; Lichess'e önerilen o. Tam olan daha fazlasını ispatlıyor; oyunda
nadiren gerekiyor, bedeli daha çok kod. Tam sürümün geri kalanı, tahtası, hamleleri ve oyunuyla,
aynı dillerde
[`arbiter-full/`](https://github.com/cuneytinan/Mateless/blob/main/arbiter-full/README.tr.md)
klasöründe.

## Neyi cevaplıyor

Hızlı sürümle aynı soruyu: **bu taraf asla mat edilemez mi?** Tahtadaki taşlar hiçbir geçerli hamle
dizisinin açamayacağı bir yapı kurduğunda evet (FIDE 5.2.2 ölü pozisyon, 6.9 süre bitimi).
Bitboard'ları ve sıranın kimde olduğunu okuyor, arama yapmıyor: hamlelere yalnızca son kuralı
bakıyor, şahların, piyonların ve fillerin hamlelerine, en fazla iki yarım hamle. **Sağlam ama tam
değil**: geçirdiği bir yapı asla açılamaz, ama geçirmediği bir pozisyon yine de ölü olabilir.

Hızlı sürümün hepsini koruyor ve dokuz kural ekliyor. Her biri yalnızca kendi durumu tahtadayken
çalışıyor; başka her pozisyonda hızlı sürümün cevabını veriyor.

- **Donmuş şahlar.** Çevresindeki her karede bir piyon duran ya da her karesine bir piyonun saldırdığı
  bir şah, karesinde donmuş, iki taraf için de duvar olarak da deneniyor: yapı o zaman tutuyorsa ve
  şahın hiç kıpırdayamayacağını gösteriyorsa bu bir kilit.
- **Önü açık piyon çiftleri.** Aynı dikeyde, aralarında tek boş kare olan bir beyaz ve bir siyah
  piyon. Ardından gelebilecek pozisyonlar, çiftin piyonlarının ne yaptığına göre ailelere
  ayrılıyor: hiçbiri oynamadı, beyaz olan boşluğa ilerledi ya da siyah olan ilerledi. Her aile bir
  kilit gibi deneniyor. En fazla 3 çift (27 aile).
- **Kutulu at, kale ve vezir.** Adım attığı her karede kendi tarafının asla kıpırdamayan
  bir taşı duran ve hiçbir rakip şahın ya da filin ulaşmadığı bir taş asla oynamaz ve asla
  alınmaz. Böyle bir taş sabit bir piyon, kutulu başka bir taş, hareketsiz bir fil (her çapraz
  komşusu aynı biçimde tutulmuş, hiçbir rakip şahın ya da filin ulaşmadığı) ya da taşın kendi
  şahı olabilir; şah donmuşsa, tarafının hiç rok hakkı kalmamışsa ve bir rokun onu kalesinin yanında
  bıraktığı yerde durmuyorsa (f1'de kaleyle g1, d1'de kaleyle c1; g8, f8, c8, d8): rok yarım hamle
  sayacını olduğu gibi bırakıyor, yani dedektör roktan sonra sorulmuyor (aşağıya bakın). Başka her
  at, kale ya da vezir dedektörü yine hemen düşürüyor.
- **İkiz filler.** Bir tarafın aynı renk karelerde iki fili artık dedektörü düşürmüyor. Kendi
  şahlarının iki kaçış karesini birden kapatabildikleri yerde mat ağı o kaçışlara güvenmiyor.
- **Pat bekçisi.** Rakip şahın alabileceği bir piyon, onu almak sahibini her seferinde pat
  ediyorsa duvar olarak kalıyor.
- **Piyon şahı tohumu.** Piyon şahındaki bir şahın erişimi, adım atabileceği karelerden başlıyor.
- **Hamlesiz rakip.** Süresi biten taraf ne oynarsa oynasın, mat edecek tarafın yasal hamlesi
  kalmıyor.
- **Zorunlu adım.** Piyon şahındaki bir şahın tek yasal hamlesi bir adımsa, cevap o adımdan sonraki
  pozisyonun kilididir.
- **Süresi biten tarafın patı.** Süresi biten tarafta yalnızca şah ve piyonlar var, mat edecek
  tarafta at, kale ya da vezir yok ve mat edecek taraf ne oynarsa oynasın süresi biten tarafın
  yasal hamlesi kalmıyor, şahı da tehdit altında olmuyor: pat. Sıra mat edecek taraftaysa, yasal
  bir hamlesi var ve her biri bunu yapıyor. Sıra süresi biten taraftaysa, tam bir yasal hamlesi var
  (terfi dört sayılıyor) ve ondan sonra mat edecek tarafın her hamlesi bunu yapıyor; mat edecek
  tarafın hiç hamlesi yoksa oyun o tek hamleyle bitmiştir. Hamlelere yalnızca bu kural bakıyor:
  süresi biten tarafın tek hamlesine, sonra mat edecek tarafın her cevabına, açmazları ve şahları
  sayarak.

Mümkün bir en passant alış onu yine hemen düşürüyor.

Ne zaman sorulacağı hızlı sürümdeki gibi: süre bittiğinde, süresi biten oyuncu için; her hamleden
sonra da, yarım hamle sayacı 0 ya da 1 iken iki taraf için (ikisi de evetse pozisyon ölü). Süresi
biten tarafın patı sessiz bir hamleden sonra da doğabilir (rakibine tek hamle bırakan bir şah
adımı gibi): Mateless bu kuralı her hamleden sonra soruyor; yalnızca o anlarda sorulan dedektör
biraz daha az ispatlar, asla yanlış ispatlamaz.

## Çağırmak

```
pieces = fromFen(fen)              // ya da Pieces'ı kendi bitboard'larından doldur
cannotBeMated(pieces, white)       // true: Beyaz (false: Siyah) asla mat edilemez
neverMated(pieces)                 // iki taraf, tek tarafın süresinde: 1 Beyaz, 2 Siyah, 3 ikisi de
                                   // (ölü pozisyon), 0 hiçbiri
```

İki yarısı ayrı ayrı da çağrılabilir: `locked` ve `stalematedFlagged` (son kural). Böylece bir program
ilkini yalnızca bir piyon hamlesi ya da alış onu değiştirmiş olabilirken, ikincisini her hamleden
sonra sorabilir.

`Pieces` on altı alan taşıyor. Tam sürüm her taş türünü ayrı ayrı, sıranın kimde olduğunu ve
her tarafın hâlâ rok yapıp yapamayacağını istiyor:

| alan | ne |
|---|---|
| beyaz piyonlar, siyah piyonlar | her tarafın piyonları |
| beyaz şah, siyah şah | her şahın karesi, tek kareli bir küme olarak |
| beyaz filler, siyah filler | her tarafın filleri |
| beyaz atlar, siyah atlar | her tarafın atları |
| beyaz kaleler, siyah kaleler | her tarafın kaleleri |
| beyaz vezirler, siyah vezirler | her tarafın vezirleri |
| sıra beyazda | sıra Beyaz'daysa true |
| en passant | sırası gelen taraf en passant alabiliyorsa true |
| beyaz rok, siyah rok | o tarafın hâlâ bir rok hakkı varsa true |

Bir kare kümesi 64 bitlik bir tamsayı: a1 = 0, b1 = 1, …, h8 = 63. `fromFen` en passant karesini
yalnızca sırası gelen tarafın bir piyonu o kareye almaya hazır duruyorsa sayıyor. O alışın yasal
olup olmadığını sormuyor. Programın bunu biliyorsa kendin ver. Rok alanını KQkq olarak ya da dikey
harfleriyle (Shredder-FEN, Chess960) okuyor ve bir hakkı yalnızca şahı kendi ilk yatayında, o
renkten bir kale de aynı yatayda şahın o yanında (harfle yazılmışsa o dikeyde) duruyorsa sayıyor. Bir
hak yalnızca kendi taşını kutulayan bir şah için önemli: hak durdukça şah rok yapıp gidebilir, yani
hiçbir şeyi tutmuyor. Mateless ayrıca dikeyleri öbür tarafınkiyle çelişen bir hakkı düşürüyor (iki
taraf için tek rok iskeleti); bu sürüm böyle bir hakkı tutuyor, yani böyle bir FEN'de Mateless'ten
az ispatlayabilir, asla fazla değil.

JavaScript ve TypeScript 64 bitte değil 32 bitte hızlı sayıyor. Bu yüzden orada her küme iki sayı:
`whitePawnsLo` (a1'den h4'e) ve `whitePawnsHi` (a5'ten h8'e). Elixir taşlarını
`Lock.new(white_king: …, black_king: …)` ile kuruyor; yazılmayan alan boş sayılıyor.

## Diller

| dil | klasör | test, klasörün içinden | denendiği sürüm |
|---|---|---|---|
| C | [`c/`](c/) | `cc -O2 -o test test.c lock.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release -- ../positions.tsv` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr -- ../positions.tsv` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (3.0 ya da sonrası gerekir) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Test.java && java Test` | Java 21 (17 ya da sonrası gerekir) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Test.kt -include-runtime -d lock.jar && java -jar lock.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (5.4 ya da sonrası gerekir) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -O3 -unsafe -inline 200 -o test lock.mli lock.ml test.ml && ./test` | OCaml 4.14 |
| Pascal | [`pascal/`](pascal/) | `fpc -O3 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 (3.0 ya da sonrası gerekir) |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Test.scala && scala Test` | Scala 2.11; 2.13 ve 3 ile henüz derlenmedi |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 ya da sonrası (türleri atarak çalıştırır); `tsc --strict` türleri denetler |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

Dart sürümü webde WebAssembly olarak derlenince çalışıyor. JavaScript'e derlenen Dart'ta 64 bitlik
tamsayı yok, orada derlenmiyor; onun yerine JavaScript sürümünü çağır.

`fromFen`, FEN'i denetlemiyor. Cevaplar bir oyunun varabileceği pozisyonlar için geçerli. Başka bir tahtada
da her dil bir cevap veriyor ve hepsi aynı cevabı veriyor: bir şah eksikse ya da iki şah yan yanaysa false.

`sh test-all.sh`, derleyicisi kurulu olan her testi çalıştırıyor. Her test her pozisyonda iki
tarafı da cevaplıyor ve `<dil>: 66914 positions, 0 wrong` yazıyor.

## Nasıl denendi

`positions.tsv`'de her satırda bir pozisyon var: FEN, sonra Beyaz asla mat edilemiyorsa 1, yoksa
0, sonra aynısı Siyah için. Hepsini tam sürümün motoru, Mateless reposundaki `site/second/mateless.js`
(`lockCannotMate`) etiketliyor. Pozisyonlar şunlar:

- hızlı sürümün denendiği pozisyonlar, Kasım 2026'daki hâliyle;
- yalnızca tam sürümün ispatladığı Lichess oyunları ve kural örnekleri, ayna görüntüleriyle;
- Lichess kilitleri, bir kurala şans verecek biçimde değiştirilmiş: bir piyon kilitlenmesi önü
  açık bir çifte ayrılmış, bir at, kale ya da vezir kendi piyonlarıyla kutulanmış, sırası gelen
  tarafın şahı bir piyon şahına girmiş, iki şah da herhangi bir yere taşınmış. Her kilit ve her
  değişiklik için kuralın ispatladığı bir pozisyon ve ispatlamadığı bir pozisyon;
- kutulu bir taşın piyon olmayan duvarları: Lichess kilitlerine aynı biçimde konmuş, kısmen
  kendi renginden hareketsiz bir filin ya da kendi şahının kutuladığı bir at, kale ya da vezir;
  piyonu ve bir filin kutuladığı bir kale ile birbirini tutan bir şah, kale ve fil, her biri filsiz
  ya da şahsız hâliyle de; aynıları bir rok hakkı kalmış olarak ve tahtanın taşıyamayacağı bir hakla;
  iki kale arasında bir şah, bir rokun şahı ve kaleyi bıraktığı yerde ve bırakmadığı yerde;
- süresi biten tarafın patı: her türden bir iki pozisyon (tek hamle bir şah adımı, bir piyon
  sürüşü, bir çift adım, bir alış, bir şah çekiş ya da oyunu hemen bitiren bir hamle; mat edecek
  taraf filli ya da filsiz, hamleleri arasında bir terfi ya da bir çift adım), chasolver'ın 19 Kasım
  listesinden ve onlardan bir iki hamle sonrasından, ayna görüntüleriyle ve her biri için kuralın
  ispatladığı ve ispatlamadığı birer yakın pozisyonla;
- iki ya da üç açık çiftli kilitler, tek çiftlilerin kilitlenmiş piyonları ayrılarak yapılmış, ve
  kıl payı kaçıranlar: buradaki başka hiçbir pozisyon, birden çok çift için bu kuralı denemiyor;
- her biri dedektörde öbürlerinin hiçbirinin fark etmediği bir değişikliği yakalayan on bir pozisyon. Böyle
  değişiklikleri tek tek aradık: C sürümünde 2.376 tane.

39.313 "asla mat edilemez" cevabının 31.116'sı hızlı sürümün. Kalanı buradaki kurallardan:

| kural | cevap |
|---|---|
| donmuş şahlar | 147 |
| yeni seviye: ikiz filler, pat bekçisi, piyon şahı tohumu | 5.663 |
| zorunlu adım | 618 |
| kutulu at, kale ve vezir (466'sının duvarlarında hareketsiz bir fil ya da şah var) | 580 |
| süresi biten tarafın patı | 117 |
| önü açık piyon çiftleri (585'i iki, 300'ü üç çiftli) | 993 |
| hamlesiz rakip | 79 |

C sürümü ayrıca rastgele değiştirilmiş 100 milyon pozisyonda (40 milyonu hızlı dedektörün) kendinden önceki,
ayrı yazılmış sürümle aynı cevabı verdi. Öbür diller de 110.000 pozisyonda daha C'nin cevaplarını veriyor: bozuk
FEN'ler, bir oyunun ulaşamayacağı tahtalar ve gerçek oyunlardan pozisyonlar.

Etiketleri Mateless reposundaki `tools/lock-full-positions.js` denetliyor.

## Ne kadar hızlı

`positions.tsv`'deki bir pozisyonu FEN'inden okuyup iki taraf için cevaplamanın ortalama süresi, 2 vCPU'lu
bir bulut makinesinin tek çekirdeğinde. Testin kendi işi (satırları okumak, cevapları karşılaştırmak) dahil,
programın açılışı dahil değil:

| dil | µs |
|---|---|
| Zig | 0,40 |
| C | 0,40 |
| C++ | 0,43 |
| Rust | 0,52 |
| Go | 0,54 |
| Crystal | 0,77 |
| OCaml | 0,88 |
| Nim | 0,98 |
| Pascal | 1,00 |
| C# | 1,17 |
| Scala | 1,27 |
| Java | 1,41 |
| Dart | 1,54 |
| Kotlin | 1,71 |
| JavaScript | 1,83 |
| TypeScript | 2,2 |
| Swift | 4,1 |
| Haskell | 4,3 |
| PHP | 17,1 |
| Lua | 22 |
| Elixir | 25 |
| Python | 64 |
| Ruby | 95 |

Onu hızlı yapan şeyler
[hızlı sürümün README'sinde](https://github.com/cuneytinan/Mateless/blob/main/lock/README.tr.md#neden-hızlı)
anlatılıyor. Burada her kural yalnızca kendi durumu tahtadayken soruluyor, önce en ucuz soru.

23 dosyanın hepsini tek kaynaktan tek bir program yazıyor: Mateless reposundaki `tools/arbiter/`. Bu yüzden
adımlar her dilde aynı. Bir şeyi değiştirmek için oradaki kaynağı değiştir ve
`python3 tools/arbiter/build.py` çalıştır. Aynı kaynak
[`arbiter-full/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter-full) içindeki dedektörü ve tam
sürümün kendi motorundakini de veriyor,
[`site/second/`](https://github.com/cuneytinan/Mateless/tree/main/site/second): `mateless.js`,
`rust/src/lock_core.rs` ve WebAssembly. Her kuralın nasıl çalıştığı ve nasıl denendiği (İngilizce):
[docs/DESIGN-FULL.md](https://github.com/cuneytinan/Mateless/blob/main/docs/DESIGN-FULL.md).

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da
reponun kökünde.

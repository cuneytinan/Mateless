# Kilit dedektörü, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in kilit dedektörü, 23 dilde, hız için yazıldı: C iki
taraf için 50 nanosaniye kadarda cevap veriyor. Her sürüm 270 ile 590 satır arası tek bir dosya ve
yalnızca kendi dilinin standart kütüphanesini kullanıyor. Hepsi adım adım aynı algoritma ve hepsi
`positions.tsv`'deki 36.299 pozisyonda Mateless'in cevaplarını veriyor.

[English](README.md) · [Nasıl çalışıyor, resimlerle](https://cuneytinan.github.io/Mateless/#how)

## Neyi cevaplıyor

**Bu taraf asla mat edilemez mi?** Piyonlar, şahlar ve filler hiçbir geçerli hamle dizisinin
açamayacağı bir yapı kurduğunda evet. FIDE bu soruyu şu anlarda soruyor:

- **süre bittiğinde** (Madde 6.9). Süresi biten oyuncu için sor. Cevap evetse rakip mat edemez
  ve oyun berabere biter;
- **her hamleden sonra** (Madde 5.2.2). İki taraf da asla mat edilemiyorsa pozisyon ölüdür ve
  oyun o an berabere biter. Kilit yalnızca bir alıştan ya da piyon hamlesinden sonra oluşur: ya
  hemen ya da bir hamle sonra. Bu yüzden yarım hamle sayacı 0 ya da 1 iken iki taraf için de sor.

Yalnızca bitboard'ları okuyor. Hamle üretmiyor, aramıyor. Tahtada at, kale ya da vezir varsa
hemen başarısız oluyor. Bir tarafın aynı renk karelerde iki fili varsa ya da en passant alış
mümkünse de öyle. **Sağlam ama tam değil**: geçirdiği bir yapı asla açılamaz, ama geçirmediği
bir pozisyon yine de ölü olabilir. Mateless'in
[bütün merdiveni](https://github.com/cuneytinan/Mateless/blob/main/README.tr.md#merdiven)
arkasına kısa bir arama ekliyor; tahtası, hamleleri ve oyunuyla tamamı, aynı dillerde,
[`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter) klasöründe.

## Çağırmak

```
pieces = fromFen(fen)              // ya da Pieces'ı kendi bitboard'larından doldur
cannotBeMated(pieces, white)       // true: Beyaz (false: Siyah) asla mat edilemez
neverMated(pieces)                 // iki taraf, tek tarafın süresinde: 1 Beyaz, 2 Siyah, 3 ikisi de
                                   // (ölü pozisyon), 0 hiçbiri
```

`Pieces` sekiz alan taşıyor:

| alan | ne |
|---|---|
| beyaz piyonlar, siyah piyonlar | her tarafın piyonları |
| beyaz şah, siyah şah | her şahın karesi, tek kareli bir küme olarak |
| beyaz filler, siyah filler | her tarafın filleri |
| diğerleri | iki tarafın atları, kaleleri ve vezirleri |
| en passant | sırası gelen taraf en passant alabiliyorsa true |

Bir kare kümesi 64 bitlik bir tamsayı: a1 = 0, b1 = 1, …, h8 = 63, satranç programlarının
çoğunun düzeni. `fromFen` en passant karesini yalnızca sırası gelen tarafın bir piyonu o kareye
almaya hazır duruyorsa sayıyor. O alışın yasal olup olmadığını sormuyor. Programın bunu biliyorsa
kendin ver.

JavaScript ve TypeScript 64 bitte değil 32 bitte hızlı sayıyor. Bu yüzden orada her küme iki sayı:
`whitePawnsLo` (a1'den h4'e) ve `whitePawnsHi` (a5'ten h8'e). Elixir taşlarını
`Lock.new(white_king: …, black_king: …)` ile kuruyor; yazılmayan alan boş sayılıyor.

Cevaplar bir oyunun ulaşabileceği pozisyonlar için geçerli. Başka bir tahtada da her dil bir cevap
veriyor ve hepsi aynı cevabı veriyor: bir şah eksikse ya da iki şah yan yanaysa false.

## Diller

| dil | klasör | test, klasörün içinden | denendiği sürüm |
|---|---|---|---|
| C | [`c/`](c/) | `cc -O2 -o test test.c lock.c && ./test` | GCC 13.3 |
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
| Scala | [`scala/`](scala/) | `scalac Lock.scala Test.scala && scala Test` | Scala 2.11; 2.12, 2.13 ve 3 için de yazıldı, ama 3 ile henüz derlenmedi |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 ya da sonrası (türleri atarak çalıştırır); `tsc --strict` türleri denetler |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

Dart sürümü webde WebAssembly olarak derlenince çalışıyor. JavaScript'e derlenen Dart'ta 64 bitlik
tamsayı yok, orada derlenmiyor; onun yerine JavaScript sürümünü çağır.

`sh test-all.sh`, derleyicisi kurulu olan her testi çalıştırıyor. Her test her pozisyonda iki
tarafı da cevaplıyor ve `<dil>: 36299 positions, 0 wrong` yazıyor.

## Nasıl denendi

`positions.tsv`'de her satırda bir pozisyon var: FEN, sonra Beyaz asla mat edilemiyorsa 1, yoksa
0, sonra aynısı Siyah için. Pozisyonlar şunlar:

- Lichess oyunlarından kilitler ve ayna görüntüleri;
- aynı kilitler, bazı yapıları açan, bazılarını açmayan küçük değişikliklerle: bir piyon
  ilerletilmiş, bir şah yer değiştirmiş, bir fil eklenmiş, bir en passant hakkı yaratılmış;
- rastgele kurulmuş kapalı yapılar;
- şahların, piyonların ve fillerin rastgele pozisyonları;
- dedektörde öbürlerinin hiçbirinin fark etmediği bir değişikliği yakalayan dört pozisyon ve ayna
  görüntüleri. Böyle değişiklikleri tek tek aradık: C sürümünde 535 tane.

Hepsini Mateless'in motoru, `mateless.js`, etiketliyor. Birlikte her kapıyı ve her sızıntıyı
cevapta defalarca belirleyici kılıyorlar. Dosyayı Mateless reposundaki
`tools/lock-positions.js` yazıyor.

## Tek paragrafta algoritma

Her şahın erişimi (bir gün durabileceği her kare) kendi karesinden büyütülüyor. Asla
kıpırdayamayan bir piyonun saldırdığı bir kareye büyümüyor. Asla kıpırdayamayan piyonlar bir
duvarın tıkadıklarıdır; duvar da karşı tarafın asla alamayacağı bir piyondur. Bir tarafın piyon
alabileceği kareler şahının erişiminden büyüyor ve hiçbir şey değişmeyene kadar böyle devam
ediyor. Şunlardan biri olursa yapı sızdırıyor:

- bir piyon terfi edebiliyor ya da alış yapabiliyor;
- bir fil bir piyonun yoluna ulaşabiliyor;
- sorulan şah, karşı tarafın saldırdığı ve kesin bir kaçış karesi olmayan bir kareye
  varabiliyor.

Mateless'in tam sürümü ayrıca her şahı karesinde, iki taraf için de duvar olarak dondurup deniyor ve
sekiz kuralı daha var; bunlar burada yok. Onun dedektörü, aynı dillerde,
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full) klasöründe. [Nasıl çalışır sekmesi](https://cuneytinan.github.io/Mateless/#how) her adımı tahtalarla
anlatıyor; [Kilit dedektörü sekmesi](https://cuneytinan.github.io/Mateless/#explore) herhangi bir
pozisyonda adım adım ilerlemeni sağlıyor.

## Neden hızlı

- **Kareler değil, kümeler.** Bir tarafın bütün piyonları ya da bir şahın erişebileceği her kare tek bir
  64 bitlik sayı ve tek bir işlem hepsini birden oynatıyor. Bir piyonun bütün yolu bir döngü değil, üç
  kaydırma.
- **İkisi birden.** İki şahın erişimi tek döngüde büyüyor, iki tarafın filleri de; turda ikişer adım. İşlemci
  ikisi üzerinde aynı anda çalışıyor.
- **Az şey iki kez soruluyor.** Son soru, yani bir şahın yakalanıp yakalanamayacağı dışında her şey iki
  taraf için aynı. Bu yüzden `neverMated` tek taraftan pek pahalı değil. En sık belirleyen şey de önce
  soruluyor.

`positions.tsv`'deki bir pozisyonu FEN'inden okuyup iki taraf için cevaplamanın ortalama süresi, 2 vCPU'lu
bir bulut makinesinin tek çekirdeğinde. Testin kendi işi (satırları okumak, cevapları karşılaştırmak) dahil,
programın açılışı dahil değil:

| dil | µs |
|---|---|
| Zig | 0,24 |
| C | 0,24 |
| C++ | 0,26 |
| Go | 0,31 |
| Rust | 0,36 |
| OCaml | 0,51 |
| Crystal | 0,56 |
| Pascal | 0,71 |
| Nim | 0,77 |
| Scala | 0,88 |
| C# | 0,92 |
| Dart | 1,17 |
| TypeScript | 1,17 |
| JavaScript | 1,18 |
| Kotlin | 1,22 |
| Java | 1,29 |
| Swift | 3,4 |
| Haskell | 3,7 |
| PHP | 6,5 |
| Elixir | 8,2 |
| Lua | 10,7 |
| Python | 25 |
| Ruby | 45 |

23 dosyanın hepsini tek kaynaktan tek bir program yazıyor: Mateless reposundaki `tools/arbiter/`. Bu yüzden
adımlar her dilde aynı. Bir şeyi değiştirmek için oradaki kaynağı değiştir ve
`python3 tools/arbiter/build.py` çalıştır. Aynı kaynak
[`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter) içindeki dedektörü ve Mateless'in kendi
motorlarındakini de veriyor: `src/lock-core.js` ve `rust/src/lock_core.rs`. Lichess için scalachess'in kendi
türleri üzerinde bir sürüm var:
[`Lock.scala`](https://github.com/cuneytinan/scalachess/blob/dead-position-lock/core/src/main/scala/mateless/Lock.scala).

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da reponun
kökünde.

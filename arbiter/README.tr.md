# Hakem, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in hakemi, 23 dilde: bir platformun oyunlarını doğru
bitirmesi için gereken her şey, tek dosyada, yalnızca kendi dilinin standart kütüphanesiyle. Bu,
Mateless'in motorunun kendisi, hız için yazılmış: bitboard'lar, sihirli bitboard'lar, tek tahtada
yapılıp geri alınan hamleler. Hepsi adım adım aynı algoritma ve hepsi bu dosyanın yanındaki 9.367
pozisyonda, 740 oyunda ve 487 hamle sayımında Mateless'in cevaplarını veriyor; aramanın oynadığı
hamle sayısı da aynı.

[English](README.md) · [Sitede dene](https://cuneytinan.github.io/Mateless/)

**Hangisi?** Programında tahta, hamleler ve oyun zaten varsa ve yalnızca statik testi istiyorsan
kilit dedektörünü al ([`lock/`](https://github.com/cuneytinan/Mateless/tree/main/lock)). Bütün cevabı
istiyorsan ya da dilinde bir satranç kütüphanesi yoksa bunu al. Tam sürümün hakemi
([`arbiter-full/`](https://github.com/cuneytinan/Mateless/blob/main/arbiter-full/README.tr.md))
daha çok şey ispatlıyor; oyunda seyrek gerekir, kodu da daha uzun.

## Neyi cevaplıyor

**Bu taraf, herhangi bir geçerli hamle dizisiyle, hâlâ mat edebilir mi?** FIDE bunu şu anlarda
soruyor:

- **süre bittiğinde ya da bir oyuncu terk ettiğinde** (Madde 6.9 ve 5.1.2): rakip mat edemiyorsa oyun
  berabere;
- **her hamleden sonra** (Madde 5.2.2): iki taraf da mat edemiyorsa pozisyon ölüdür ve oyun o an
  berabere biter.

Üç basamak cevaplıyor, en ucuzu önce:

1. **materyal testi**: karşı tarafın mat etmeye yetecek taşı hiç yok;
2. **kilit dedektörü**: piyonlar, şahlar ve filler hiçbir hamlenin açamayacağı bir yapı kuruyor;
3. **Domino araması**: her geçerli hamle dizisi 3 ply içinde ve toplam 10 hamle içinde ya patla ya da
   üstteki basamaklardan birinin ispatladığı bir pozisyonla bitiyor.

**Sağlam ama tam değil**: ispatladığı kesindir. İspatlayamadığı açık kalır; o zaman taraf, bugün
satranç sunucularının yaptığı gibi, mat edebilir sayılır.

## Çağırmak

Her sürümde aynı fonksiyonlar var, adları kendi dilinin alışkanlığıyla yazılı:

```
position = readFen(fen, strict)               // hiçbir oyunun varamayacağı FEN'i nedeniyle geri çevirir
legalMoves(position, moves)                   // standart satranç ve Chess960; kaç hamle olduğunu söyler
perft(position, depth)                        // bütün geçerli hamle dizilerinin sayısı

search = newSearch()                          // aramaların belleği: her iş parçacığına bir tane
cannotBeMated(search, position, white)        // ispatlandı mı, hangi basamakla, kaç hamle arandı

game = newGame(position)                      // seçenekler: 50 hamle kuralı, üç tekrar
gamePlay(game, from, to, promotion)           // false: geçersiz hamle ya da oyun bitmiş
game.result                                   // sürüyor ya da nasıl bittiği
game.position, game.repetitions               // şimdiki pozisyon ve kaçıncı kez geldiği
gameVerdict(game, white, resigns)             // Beyaz'ın süresi şimdi biterse ya da Beyaz terk ederse sonuç
gameCanClaim(game)                            // sırası gelen oyuncu beraberlik isteyebilir mi?
```

Bir kare bir sayı: a1 = 0, b1 = 1, …, h8 = 63. Geçerli bir hamle `çıkış | varış << 6 | işaret << 12`;
işaretler rok (1), en passant (2), çift adım (4) ve terfi (8) diyor; terfi listede dört taşı için bir
kez duruyor. **Rok, şahın kendi kalesinin üstüne hamlesi** (e1g1 değil, e1h1); Chess960'ta da standart
satrançta da böyle. Neden de sonuç da birer sayı; adları `REASON_NAMES` ve `RESULT_NAMES` içinde.
Kesin adlar ve türler her dosyanın içinde (arayüz 15. bölümde) ve yanındaki testte; test hepsini
çağırıyor.

`cannotBeMated` mat edilecek tarafı soruyor: Beyaz için true, *Siyah*'ın asla
kazanamayacağı demek. Nedeni şunlardan biri:

| neden | ispat | ne |
|---|---|---|
| material, lock, domino | var | ispatlayan basamak |
| mate | yok | arama bir mata rastladı: taraf mat edilebilir |
| horizon, budget | yok | arama son ply'ına ya da 10 hamlesinin sonuna vardı: bilinmiyor |

### Oyun

Bir oyun her hamleden sonra iki tarafı da soruyor ve bulduğunu saklıyor: mat edemeyeceği bir kez
ispatlanan taraf öyle kalıyor. Her hamleden sonra şu sırayla bakıyor: mat ve pat, hamle kuralı,
tekrar, ölü pozisyon. Kendiliğinden 75 hamle kuralında ve beş tekrarda bitiyor; seçeneklerle, bazı
sunucuların yaptığı gibi, 50 hamle kuralında ve üç tekrarda. Sonuçlar:

| sonuç | anlamı |
|---|---|
| ongoing | sürüyor |
| white checkmates, black checkmates, stalemate | mat, pat |
| 75-move rule, fivefold repetition, dead position | kendiliğinden beraberlik |
| 50-move rule, threefold repetition | seçilirse kendiliğinden beraberlik |
| white wins on time, white wins by resignation (ve black …) | süreyle, terkle kazanç |
| draw on time, draw on resignation | rakip mat edemediği için berabere |

Saat, beraberlik teklifi, SAN ve PGN platformun işi. Hamle geri almak için önceki oyunları sakla ya da
hamleleri yeniden oynat.

### FEN okumak

Rok alanı KQkq olarak ya da kalelerin sütunlarıyla (HAha) yazılabilir. Tahtanın izin vermediği rok
hakkı düşüyor; en passant karesi yalnızca oraya geçerli bir alış varsa kalıyor. Hiçbir oyunun
varamayacağı bir FEN tek kelimeyle geri çevriliyor:

| kelime | neden |
|---|---|
| syntax | okunamıyor |
| kings, pawnrank, oppcheck | iki taraftan birinde tek şah yok; birinci ya da sekizinci yatayda piyon var; sırası gelmeyen taraf şah altında |
| pawns, pieces, promo | 8'den çok piyon ya da 16'dan çok taş; eksik piyonlardan çok terfi etmiş taş |
| captures | piyonlar, karşı tarafın kaybettiği taştan çok alışla sütun değiştirmiş |
| checks | hiçbir son hamle bu şahı vermiş olamaz |

Son üç satırın kelimeleri yalnızca sıkı okurken soruluyor; varsayılan budur. Kurgu pozisyonlar çoğu
zaman sıkı olmadan okunur.

## Diller

| dil | klasör | test, klasörün içinden | denendiği sürüm |
|---|---|---|---|
| C | [`c/`](c/) | `cc -O2 -o test test.c mateless.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (3.0 ya da sonrası gerekir) |
| Elixir | [`elixir/`](elixir/) | `elixir -r mateless.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Mateless.java Test.java && java Test` | Java 21 (17 ya da sonrası gerekir) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Mateless.kt Test.kt -include-runtime -d mateless.jar && java -jar mateless.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (5.4 ya da sonrası gerekir) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -O3 -unsafe -inline 200 -o test mateless.mli mateless.ml test.ml && ./test` | OCaml 4.14 |
| Pascal | [`pascal/`](pascal/) | `fpc -O3 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Mateless.scala Test.scala && scala Test` | Scala 2.11; 2.13 ve 3 ile henüz derlenmedi |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Mateless.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 ya da sonrası (türleri atarak çalıştırır); `tsc --strict` türleri denetler |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

Webde Dart sürümü WebAssembly istiyor: JavaScript'e derlenen Dart'ta 64 bitlik tam sayı yok. Orada
JavaScript sürümünü de çağırabilirsin.

`sh test-all.sh`, derleyicisi kurulu olan her testi çalıştırıyor. Her biri
`<dil>: 9367 positions, 740 games, 487 perfts, 0 wrong` yazıyor.

## Nasıl denendi

Mateless reposundaki `tools/arbiter-tests.js`'in yazdığı üç dosyayla. İçlerindeki her cevap
Mateless'in kendi motorunun, `mateless.js`'in:

- **`positions.tsv`**: sıkı ve sıkı olmadan okunan 9.367 FEN. Her biri için ya geri çevrildiği kelime
  ya da okunan (rok kaleleri, en passant karesi, yarım hamle sayacı) ve Beyaz ile Siyah için ispat:
  basamak ya da neden, ve aramanın oynadığı hamle sayısı. Süreden kaybedilen Lichess oyunlarından,
  kurgu problemlerden, rastgele standart ve Chess960 oyunlarından ve bunların küçük değişikliklerinden
  geliyorlar; her kural birkaç cevabı belirlesin diye seçildiler.
- **`games.tsv`**: her kural çiftiyle, hamle hamle oynanan 740 oyun: her pozisyonun tekrar sayısı,
  nerede beraberlik istenebileceği, sonuç, her tarafın mat edemeyeceğinin ispatlandığı ply, sonda süre
  biterse ve terk edilirse sonuç.
- **`perft.tsv`**: standart satrançta ve Chess960'ta bütün geçerli hamle dizilerinin 487 sayımı;
  183'ü aşağıdaki listede de var.

Her birinin birkaç satırı, öbürlerinin hepsinin gözünden kaçan bir hatayı yakaladığı için seçildi
(aşağıda).

**Başkalarının yayımladığı hamle sayıları.** `perft-published.tsv`'de 7.888 pozisyon var, yazarlarının verdiği
sayılarla, derinlik 8'e kadar: Chess Programming Wiki'ninkiler; rok, en passant, terfi, açmaz, şah ve pat için
seçilmiş listeler (Martin Sedlak'ın, John Merlino'nun, Roman Hartmann'ın ve başkalarının), Marcel van
Kervinck'in rastgele oyunlardan pozisyonları ve 960 Chess960 pozisyonu. `sh test-all.sh --perft` bunları her
sürüme soruyor, her pozisyonu dilin hızının yettiği derinlikte: 18 dilde 4,9 milyar hamle dizisi, Elixir ve
Lua'da 105 milyon, PHP, Python ve Ruby'de 18 milyon. Yanlış yok. Stockfish 16 da aynı sayıları veriyor.

Bu dosyaların dışında her sürüm aynı türden daha büyük bir setle de denendi, hiç yanlış cevap çıkmadı:
237.403 pozisyon, her biri iki tarafı birden soran 60.000 kısa oyun ve Chess960'tan 200 hamle sayımı.
Her sürüm 40.000 bozuk FEN'i (kesilmiş, karıştırılmış, çok uzun, başka alfabelerden harfli) aynı biçimde
okudu ya da geri çevirdi; hiçbiri çökmedi, takılmadı.

Testler de denendi. C sürümünün kodunun her yeri bilerek, tek tek bozuldu: bir işaret, bir sayı, bir
karşılaştırma. Bu 2.564 hatanın 2.107'sini buradaki dosyalar yakalıyor. Kalan 457'si büyük sette de
hiçbir cevabı değiştirmiyor: gördüğümüz kadarıyla yalnızca hıza ya da belleğe dokunuyorlar ya da
zaten bilinen bir şeye ikinci kez bakıyorlar.

## Nasıl hızlı

Bu, her dilde, Mateless'in motorunun kendisi. Kısa olsun diye içinden hiçbir şey çıkarılmadı:

- **Bitboard'lar.** Her kare kümesi 64 bitlik bir sayı: her türden ve renkten taşlar, bir tarafın
  vurduğu kareler, açmazlar, bir şahın gidebileceği yerler. JavaScript, TypeScript ve Elixir yalnız daha
  küçük sayılarla hızlı; orada her küme iki yarım.
- **Sihirli bitboard'lar.** Bir kalenin, filin ya da vezirin vurduğu kareler bir çarpma ve bir tablo
  bakışı.
- **Tek tahta.** Hamleler aynı tahtada yapılıp geri alınıyor. Açmazlar ve şahlar bir pozisyonda bir kez
  bulunuyor; üretilen her hamle geçerli, hiçbiri denenip atılmıyor.
- **Kesin hash.** Bir pozisyon dört tane 64 bitlik sayı. Aramalar ve tekrarlar bunları karşılaştırıyor;
  tabloları tek adımda boşalıyor.
- **Az soru.** Bir statik test yalnızca cevabını değiştirebilecek bir hamleden sonra soruluyor; oyunda
  iki tarafa tek arama yetiyor.

23 dosyanın hepsini tek bir kaynaktan tek bir program yazıyor (Mateless reposunda `tools/arbiter/`);
adımlar bu yüzden hepsinde aynı. Bir şey değiştirmek için oradaki kaynağı değiştir ve
`python3 tools/arbiter/build.py` çalıştır.

2 vCPU'lu bir bulut makinesinin tek çekirdeğinde: perft'le sayılan geçerli hamleler, saniyede milyon
(başlangıç 6, bir oyun ortası 5 derinlikte; yavaş dillerde bir eksik); ve FEN'inden okunan, iki tarafı
da sorulan ve dosyayla karşılaştırılan bir pozisyon, 270.020 Lichess pozisyonunun ortalaması (süreden
kaybedilen 204.484 oyun, gerçek oyunlardan 65.536 pozisyon). Programın açılması sayılmadı. Testin kendi
işi, satırları okumak ve metinleri karşılaştırmak, ikinci sayının içinde; Haskell'de
yarısından çoğu o. Zig, üstünde çalıştığı işlemciye göre derliyor, öbürleri her işlemciye göre.

| dil | geçerli hamle, saniyede milyon | bir Lichess pozisyonu, µs |
|---|---|---|
| Zig | 602 | 0,77 |
| Rust | 502 | 1,17 |
| Crystal | 483 | 2,4 |
| Nim | 467 | 1,99 |
| C | 396 | 1,07 |
| C++ | 388 | 1,53 |
| Go | 376 | 2,3 |
| Swift | 262 | 6,9 |
| Java | 262 | 6,1 |
| OCaml | 248 | 2,5 |
| Kotlin | 246 | 7,3 |
| Scala | 226 | 8,7 |
| Haskell | 202 | 18,5 |
| Dart | 181 | 3,9 |
| Pascal | 133 | 2,9 |
| C# | 122 | 6,7 |
| JavaScript | 97 | 4,6 |
| TypeScript | 79 | 5,3 |
| Elixir | 17,6 | 44 |
| Lua | 7,7 | 51 |
| PHP | 3,7 | 44 |
| Python | 2,1 | 88 |
| Ruby | 1,32 | 105 |

Bu, Mateless'in hızlı sürümü, Lichess'e önerileni. Tam sürümün ekleri (donmuş şahlar ve
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full) klasöründeki öbür kurallar,
hamlesiz kalan rakip, aramanın ikinci kademesi, ispatta sayılan kurallar)
[`arbiter-full/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter-full) klasöründe.

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da reponun
kökünde.

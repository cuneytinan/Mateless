# Hakem, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in hakemi, en sade hâliyle, 23 dilde: bir
platformun oyunlarını doğru bitirmesi için gereken her şey,
[kilit dedektörünün](https://github.com/cuneytinan/Mateless/blob/main/lock/README.tr.md) dosyasının
yanında tek bir dosyada. Her sürüm 500 ile 1.100 satır arası ve yalnızca kendi dilinin standart
kütüphanesini kullanıyor. Hepsi adım adım aynı algoritma ve hepsi bu dosyanın yanındaki 9.303
pozisyonda, 700 oyunda ve 306 hamle sayımında Mateless'in cevaplarını veriyor; aramanın oynadığı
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
position = readFen(fen)                    // hiçbir oyunun varamayacağı FEN'i nedeniyle geri çevirir
legalMoves(position)                       // standart satranç ve Chess960
afterMove(position, move)

cannotBeMated(position, white)             // ispatlandı mı, hangi basamakla, kaç hamle arandı

game = Game(position)                      // seçenekler: 50 hamle kuralı, üç tekrar
game.play(move)                            // false: geçersiz hamle ya da oyun bitmiş
game.result                                // "ongoing" ya da oyunun nasıl bittiği
game.verdict(white)                        // Beyaz'ın süresi şimdi biterse sonuç
game.verdict(white, resigns)               // Beyaz şimdi terk ederse sonuç
game.canClaim                              // sırası gelen oyuncu beraberlik isteyebilir mi?
```

Bir kare bir sayı: a1 = 0, b1 = 1, …, h8 = 63. Bir hamlede çıkılan kare, varılan kare ve terfi var.
**Rok, şahın kendi kalesinin üstüne hamlesi olarak yazılıyor** (e1g1 değil, e1h1); Chess960'ta da
standart satrançta da böyle.

`cannotBeMated(position, white)` mat edilecek tarafı soruyor: Beyaz için true, *Siyah*'ın asla
kazanamayacağı demek. Nedeni şunlardan biri:

| neden | ispat | ne |
|---|---|---|
| material, lock, domino | var | ispatlayan basamak |
| mate | yok | arama bir mata rastladı: taraf mat edilebilir |
| horizon, budget | yok | arama son ply'ına ya da 10 hamlesinin sonuna vardı: bilinmiyor |

### Oyun

`Game` her hamleden sonra iki tarafı da soruyor ve bulduğunu saklıyor: mat edemeyeceği bir kez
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
| C | [`c/`](c/) | `cc -O2 -o test test.c arbiter.c lock.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (3.0 ya da sonrası gerekir) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex -r arbiter.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Arbiter.java Test.java && java Test` | Java 21 (17 ya da sonrası gerekir) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Arbiter.kt Test.kt -include-runtime -d arbiter.jar && java -jar arbiter.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (5.3 ya da sonrası gerekir) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -o test lock.mli lock.ml arbiter.mli arbiter.ml test.ml && ./test` | OCaml 4.14 (4.13 ya da sonrası gerekir) |
| Pascal | [`pascal/`](pascal/) | `fpc -O2 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Arbiter.scala Test.scala && scala Test` | Scala 2.11; 2.13 ve 3 ile henüz derlenmedi |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Arbiter.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 ya da sonrası (türleri atarak çalıştırır); `tsc --strict` türleri denetler |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

Her klasördeki kilit dedektörü dosyası
[`lock/`](https://github.com/cuneytinan/Mateless/tree/main/lock) klasöründekinin aynısı, hiç
değiştirilmedi. Webde Dart sürümü, kilit dedektörü gibi, WebAssembly istiyor; orada JavaScript
sürümünü de çağırabilirsin.

`sh test-all.sh`, derleyicisi kurulu olan her testi çalıştırıyor. Her biri
`<dil>: 9303 positions, 700 games, 306 perfts, 0 wrong` yazıyor.

## Nasıl denendi

Mateless reposundaki `tools/arbiter-tests.js`'in yazdığı üç dosyayla. İçlerindeki her cevap
Mateless'in kendi motorunun, `mateless.js`'in:

- **`positions.tsv`**: sıkı ve sıkı olmadan okunan 9.303 FEN. Her biri için ya geri çevrildiği kelime
  ya da okunan (rok kaleleri, en passant karesi, yarım hamle sayacı) ve Beyaz ile Siyah için ispat:
  basamak ya da neden, ve aramanın oynadığı hamle sayısı. Süreden kaybedilen Lichess oyunlarından,
  kurgu problemlerden, rastgele standart ve Chess960 oyunlarından ve bunların küçük değişikliklerinden
  geliyorlar; her kural birkaç cevabı belirlesin diye seçildiler.
- **`games.tsv`**: her kural çiftiyle, hamle hamle oynanan 700 oyun: her pozisyonun tekrar sayısı,
  nerede beraberlik istenebileceği, sonuç, her tarafın mat edemeyeceğinin ispatlandığı ply, sonda süre
  biterse ve terk edilirse sonuç.
- **`perft.tsv`**: standart satrançta ve Chess960'ta bütün geçerli hamle dizilerinin 306 sayımı.

Bu dosyaların dışında her sürüm aynı türden daha büyük setlerle de denendi, hiç yanlış cevap
çıkmadı: Elixir, Lua, PHP, Python ve Ruby 29.998 pozisyon ve 2.498 oyunla, öbür 18 dil 237.000'er
pozisyon ve 21.000'er oyunla. Her sürüm 40.000 bozuk FEN'i (kesilmiş, karıştırılmış, çok uzun, başka
alfabelerden harfli) aynı biçimde okudu ya da geri çevirdi; hiçbiri çökmedi, takılmadı. Testler de
denendi: her sürüme bilerek, tek tek konan 11 hatanın hepsi yakalandı; C sürümünde 89 hatanın 88'i
(sonuncusu hiçbir cevabı değiştirmiyor).

## Neyi dışarıda bırakıyor

Mateless'in motoru hız için yazıldı: bitboard'lar, sihirli sayılar, tek tahtada yapılıp geri alınan
hamleler, iki taraf için tek arama ve her statik test yalnızca cevabını değiştirebilecek bir
hamleden sonra. Bu sürüm bunların hepsini dışarıda bırakıyor ki okunabilsin ve başka programlara
taşınabilsin: tahta 64 harf, bir pozisyon hiç değişmiyor, geçerli hamle de sonrasında şahın tehdit
altında kalmadığı hamle. Bu yüzden daha yavaş: bir pozisyonun iki tarafı C sürümünde 10 mikrosaniye
kadar, Python sürümünde yarım milisaniye kadar sürüyor; Mateless'in kendi Rust kütüphanesinde bir
mikrosaniyeden az. Hız önemliyse Mateless'in kendisini kullan: `mateless.js`, `mateless.wasm` ya da
`rust/` klasöründeki Rust kütüphanesi.

Bu, Mateless'in hızlı sürümü, Lichess'e önerileni. Tam sürümün ekleri (donmuş şahlar ve
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full) klasöründeki öbür kurallar,
hamlesiz kalan rakip, aramanın ikinci kademesi, ispatta sayılan kurallar)
[`arbiter-full/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter-full) klasöründe.

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da reponun
kökünde.

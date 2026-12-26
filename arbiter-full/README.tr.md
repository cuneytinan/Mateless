# Tam hakem, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in tam sürümünün hakemi, en sade hâliyle, 23
dilde; diller hızlı sürümünkilerle aynı
([`arbiter/`](https://github.com/cuneytinan/Mateless/blob/main/arbiter/README.tr.md)). Her birinde
tam [kilit dedektörünün](https://github.com/cuneytinan/Mateless/blob/main/lock-full/README.tr.md)
dosyasının yanında iki dosya var: 600 ile 1.300 satır arası hakem ve 200 ile 420 satır arası saat
sınırı. Yalnızca kendi dillerinin standart kütüphanesini kullanıyorlar. Hepsi adım adım aynı
algoritma ve hepsi bu dosyanın yanındaki 4.529 pozisyonda, 250 oyunda ve 2 hamle sayımında
Mateless'in tam sürümünün cevaplarını veriyor; aramaların oynadığı hamle sayısı da aynı.

[English](README.md) · [Hızlı sürüm](https://github.com/cuneytinan/Mateless/blob/main/arbiter/README.tr.md) · [Sitede dene](https://cuneytinan.github.io/Mateless/)

**Hangisi?** Hızlı sürüm tek dosya ve üç basamak; her oyunun her hamlesinden sonra çalışsın diye
yazıldı ve Lichess'e önerilen de o. Tam sürüm daha çok şey ispatlıyor; oyunda seyrek gerekir, karşılığı
daha çok kod ve daha çok zaman.

## Neyi cevaplıyor

**Bu taraf, herhangi bir geçerli hamle dizisiyle, hâlâ mat edebilir mi?** FIDE bunu şu anlarda
soruyor:

- **süre bittiğinde ya da bir oyuncu terk ettiğinde** (Madde 6.9 ve 5.1.2): rakip mat edemiyorsa oyun
  berabere;
- **her hamleden sonra** (Madde 5.2.2): iki taraf da mat edemiyorsa pozisyon ölüdür ve oyun o an
  berabere biter.

Basamaklar, biri ispatlayana kadar sırayla cevaplıyor:

1. **material**: karşı tarafın mat etmeye yetecek taşı hiç yok;
2. **lock**: tam kilit dedektörü: piyonlar, şahlar ve kutulu taşlar hiçbir hamlenin açamayacağı bir yapı
   kuruyor ya da karşı taraf ne oynarsa oynasın pat oluyor;
3. **domino**: her geçerli hamle dizisi 3 ply içinde ve toplam 10 hamle içinde ya patla ya da üstteki
   basamaklardan birinin ispatladığı bir pozisyonla bitiyor;
4. **stuck**: karşı tarafın yalnızca şahı ve piyonları var ve sorulan taraf ne oynarsa oynasın karşı
   taraf hamlesiz kalıyor;
5. **deep**: aynı arama bir daha, 9 ply ve 5.000 hamleyle;
6. **rules**: oyun daha önce hamle kuralıyla ya da tekrarla bitiyor.

4 ve 5. basamaklar yalnızca 3. basamak bir mata rastlamadan başarısız olursa soruluyor. 6. basamak
yalnızca bir kural varsa soruluyor: hamle kuralına yaklaşınca (son 40 ply'da) her diziyi kuralın oyunu
bitirdiği yerde bitiren, bir alıştan ya da piyon hamlesinden sonrasını öbür basamaklara soran, 200.000
hamlelik bir arama; daha önce ise, bir pozisyonun beraberlik için bir kez daha gelmesi yetiyorsa, o
pozisyonları son sayan 5. basamağın araması. Bunların ilkini saat sınırı kısa tutuyor: hiç hamle
oynamadan, kural oyunu bitirene kadar ne bir mat ne bir alış ne de bir piyon hamlesi gelebileceğini
söylüyor.

**Sağlam ama tam değil**: ispatladığı kesindir. İspatlayamadığı açık kalır; o zaman taraf, bugün
satranç sunucularının yaptığı gibi, mat edebilir sayılır.

## Çağırmak

Her sürümde aynı fonksiyonlar var, adları kendi dilinin alışkanlığıyla yazılı:

```
position = readFen(fen)                    // hiçbir oyunun varamayacağı FEN'i nedeniyle geri çevirir
legalMoves(position)                       // standart satranç ve Chess960
afterMove(position, move)

cannotBeMated(position, white)             // ispatlandı mı, hangi basamakla, kaç hamle arandı
cannotBeMated(position, white, 150)        // aynısı, 75 hamle kuralıyla (100: 50 hamle kuralı)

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
kazanamayacağı demek. Son değer, oyunun alışsız ve piyon hamlesiz kaç ply sonra kendiliğinden
bittiği; verilmezse oyunu hiçbir kural bitirmiyor. Neden şunlardan biri:

| neden | ispat | ne |
|---|---|---|
| material, lock, domino, stuck, deep, rules | var | ispatlayan basamak |
| mate | yok | arama bir mata rastladı: taraf mat edilebilir |
| horizon, budget | yok | son arama son ply'ına ya da hamlelerinin sonuna vardı: bilinmiyor |

### Oyun

`Game` her hamleden sonra iki tarafı da, oynadığı kurallarla soruyor ve bulduğunu saklıyor: mat
edemeyeceği bir kez ispatlanan taraf öyle kalıyor. Bir kural ancak oyunu kendiliğinden bitiriyorsa
bayrak indirebilir: 50 hamle kuralı ya da üç tekrar yalnızca istenebilen bir beraberlikse oyuncular
oynamayı sürdürebilir; bu yüzden `Game` bunları yalnızca seçilmişlerse sayıyor. Her hamleden sonra
şu sırayla bakıyor: mat ve pat, hamle kuralı, tekrar, ölü pozisyon. Kendiliğinden 75 hamle kuralında
ve beş tekrarda bitiyor; seçeneklerle, bazı sunucuların yaptığı gibi, 50 hamle kuralında ve üç
tekrarda. Sonuçlar:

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
| C | [`c/`](c/) | `cc -O2 -o test test.c arbiter.c clock.c lock.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (3.0 ya da sonrası gerekir) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex -r clock.ex -r arbiter.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Clock.java Arbiter.java Test.java && java Test` | Java 21 (17 ya da sonrası gerekir) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Clock.kt Arbiter.kt Test.kt -include-runtime -d arbiter.jar && java -jar arbiter.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (5.3 ya da sonrası gerekir) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -o test lock.mli lock.ml clock.mli clock.ml arbiter.mli arbiter.ml test.ml && ./test` | OCaml 4.14 (4.13 ya da sonrası gerekir) |
| Pascal | [`pascal/`](pascal/) | `fpc -O2 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Clock.scala Arbiter.scala Test.scala && scala Test` | Scala 2.11; 2.13 ve 3 ile henüz derlenmedi |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Clock.swift Arbiter.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 ya da sonrası (türleri atarak çalıştırır); `tsc --strict` türleri denetler |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

Her klasördeki kilit dedektörü dosyası
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full) klasöründekinin aynısı, hiç
değiştirilmedi. Webde Dart sürümü, kilit dedektörü gibi, WebAssembly istiyor; orada JavaScript
sürümünü de çağırabilirsin.

`sh test-all.sh`, derleyicisi kurulu olan her testi çalıştırıyor. Her biri
`<dil>: 4529 positions, 250 games, 2 perfts, 0 wrong` yazıyor.

## Nasıl denendi

Mateless reposundaki `tools/arbiter-tests.js --full`'un yazdığı üç dosyayla. İçlerindeki her cevap tam
sürümün kendi motorunun, `site/second/mateless.js`'in:

- **`positions.tsv`**: sıkı ve sıkı olmadan okunan 4.529 FEN; bir bölümü 75 ya da 50 hamle kuralıyla
  soruluyor. Her biri için ya geri çevrildiği kelime ya da okunan (rok kaleleri, en passant karesi,
  yarım hamle sayacı) ve Beyaz ile Siyah için ispat: basamak ya da neden, ve aramaların oynadığı hamle
  sayısı. Süreden kaybedilen Lichess oyunlarından, kurgu problemlerden, rastgele standart ve Chess960
  oyunlarından, hamle kuralına yakın oyun sonlarından ve bunların küçük değişikliklerinden geliyorlar;
  her kural birkaç cevabı belirlesin diye seçildiler. 22'si elle seçildi.
- **`games.tsv`**: her kural çiftiyle, hamle hamle oynanan 250 oyun: her pozisyonun tekrar sayısı,
  nerede beraberlik istenebileceği, sonuç, her tarafın mat edemeyeceğinin ispatlandığı ply, sonda süre
  biterse ve terk edilirse sonuç.
- **`perft.tsv`**: standart satrançta ve Chess960'ta bütün geçerli hamle dizilerinin 2 sayımı. Hamleler
  hızlı sürümünkilerle aynı; orada 306 sayımla denendiler.

Bu dosyaların dışında her sürüm aynı türden daha büyük setlerle de denendi, hiç yanlış cevap
çıkmadı: Elixir, Lua, Python ve Ruby 37.000'er pozisyonla, öbür 19 dil 255.000'den fazla pozisyonla
(bunların 6.000 ile 110.000 arası hamle kuralına yakın), hepsi 750 oyunla daha. Her sürüm 40.000 bozuk
FEN'i (kesilmiş, karıştırılmış, çok uzun, başka alfabelerden harfli) aynı biçimde okudu ya da geri
çevirdi; hiçbiri çökmedi, takılmadı. Testler de denendi: her sürüme bilerek, tek tek konan 10 hatanın
hepsi yakalandı; C sürümünün yeni bölümlerinde 66 hatanın 61'i (öbür beşi hiçbir cevabı değiştirmiyor
ya da yalnızca bu dosyalarda olmayan cevapları değiştiriyor).

## Neyi dışarıda bırakıyor

Mateless'in motoru hız için yazıldı: bitboard'lar, sihirli sayılar, tek tahtada yapılıp geri alınan
hamleler ve iki taraf için tek arama. Bu sürüm bunların hepsini dışarıda bırakıyor ki okunabilsin ve
başka programlara taşınabilsin: tahta 64 harf, bir pozisyon hiç değişmiyor, geçerli hamle de
sonrasında şahın tehdit altında kalmadığı hamle. Bu yüzden daha yavaş: bir pozisyonun iki tarafı C
sürümünde ortalama 40 mikrosaniye, Python sürümünde 1,5 milisaniye kadar sürüyor. Hamle kuralına
yakınken 6. basamağın araması uzuyor: C'de ortalama yarım milisaniye, en kötüsünde, iki taraf da
200.000 hamlesini bitirdiğinde, 0,7 saniye. Bunun için C sürümünün saat dosyası öbürlerinden fazlasını
yapıyor: her kare kümesini örtmenin en ucuz yolunu saklıyor, kapanamayacak bir mat ağını da baştan
eliyor. Cevaplar aynı, ama öbür diller orada çok daha yavaş: o en kötü pozisyon Rust'ta 9 saniye,
JavaScript'te 25 saniye, Python'da 4 dakika sürüyor.

Hız önemliyse Mateless'in kendisini kullan: tam sürümün JavaScript, WebAssembly ve Rust hâli
[`site/second/`](https://github.com/cuneytinan/Mateless/tree/main/site/second) klasöründe; sitenin
Motor sekmesi de onu paket olarak hazırlıyor.

Sitedeki hakemin üçüncü kademesi (150 ply ve 5.000.000 hamle, oyundan sonraki analiz için) burada yok;
motorda da yok.

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da reponun
kökünde.

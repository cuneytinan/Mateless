# Tam hakem, tek başına

[Mateless](https://github.com/cuneytinan/Mateless)'in tam sürümünün hakemi, 23 dilde; diller hızlı
sürümünkilerle aynı
([`arbiter/`](https://github.com/cuneytinan/Mateless/blob/main/arbiter/README.tr.md)). Tek dosya,
yalnızca kendi dilinin standart kütüphanesiyle. Bu, Mateless'in motorunun kendisi, hız için
yazılmış: bitboard'lar, sihirli bitboard'lar, tek tahtada yapılıp geri alınan hamleler. Hepsi adım
adım aynı algoritma ve hepsi bu dosyanın yanındaki 4.752 pozisyonda, 298 oyunda ve 182 hamle sayımında
Mateless'in tam sürümünün cevaplarını veriyor; aramaların oynadığı hamle sayısı da aynı.

[English](README.md) · [Hızlı sürüm](https://github.com/cuneytinan/Mateless/blob/main/arbiter/README.tr.md) · [Sitede dene](https://cuneytinan.github.io/Mateless/)

**Hangisi?** Hızlı sürüm üç basamak; her oyunun her hamlesinden sonra çalışsın diye yazıldı ve
Lichess'e önerilen de o. Tam sürüm daha çok şey ispatlıyor; oyunda seyrek gerekir, karşılığı daha çok
kod ve biraz daha çok zaman.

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
position = readFen(fen, strict)               // hiçbir oyunun varamayacağı FEN'i nedeniyle geri çevirir
legalMoves(position, moves)                   // standart satranç ve Chess960; kaç hamle olduğunu söyler
perft(position, depth)                        // bütün geçerli hamle dizilerinin sayısı

search = newSearch()                          // aramaların belleği: her iş parçacığına bir tane
cannotBeMated(search, position, white, 0)     // ispatlandı mı, hangi basamakla, kaç hamle arandı
cannotBeMated(search, position, white, 150)   // aynısı, 75 hamle kuralıyla (100: 50 hamle kuralı)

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
kazanamayacağı demek. Son değer, oyunun alışsız ve piyon hamlesiz kaç ply sonra kendiliğinden
bittiği; 0: oyunu hiçbir kural bitirmiyor. Neden şunlardan biri:

| neden | ispat | ne |
|---|---|---|
| material, lock, domino, stuck, deep, rules | var | ispatlayan basamak |
| mate | yok | arama bir mata rastladı: taraf mat edilebilir |
| horizon, budget | yok | son arama son ply'ına ya da hamlelerinin sonuna vardı: bilinmiyor |

### Oyun

Bir oyun her hamleden sonra iki tarafı da, oynadığı kurallarla soruyor ve bulduğunu saklıyor: mat
edemeyeceği bir kez ispatlanan taraf öyle kalıyor. Bir kural ancak oyunu kendiliğinden bitiriyorsa
bayrak indirebilir: 50 hamle kuralı ya da üç tekrar yalnızca istenebilen bir beraberlikse oyuncular
oynamayı sürdürebilir; bu yüzden oyun bunları yalnızca seçilmişlerse sayıyor. Her hamleden sonra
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
`<dil>: 4752 positions, 298 games, 182 perfts, 0 wrong` yazıyor.

## Nasıl denendi

Mateless reposundaki `tools/arbiter-tests.js --full`'un yazdığı üç dosyayla. İçlerindeki her cevap tam
sürümün kendi motorunun, `site/second/mateless.js`'in:

- **`positions.tsv`**: sıkı ve sıkı olmadan okunan 4.752 FEN; bir bölümü 75 ya da 50 hamle kuralıyla
  soruluyor. Her biri için ya geri çevrildiği kelime ya da okunan (rok kaleleri, en passant karesi,
  yarım hamle sayacı) ve Beyaz ile Siyah için ispat: basamak ya da neden, ve aramaların oynadığı hamle
  sayısı. Süreden kaybedilen Lichess oyunlarından, kurgu problemlerden, rastgele standart ve Chess960
  oyunlarından, hamle kuralına yakın oyun sonlarından ve bunların küçük değişikliklerinden geliyorlar;
  her kural birkaç cevabı belirlesin diye seçildiler. 22'si elle seçildi.
- **`games.tsv`**: her kural çiftiyle, hamle hamle oynanan 298 oyun: her pozisyonun tekrar sayısı,
  nerede beraberlik istenebileceği, sonuç, her tarafın mat edemeyeceğinin ispatlandığı ply, sonda süre
  biterse ve terk edilirse sonuç.
- **`perft.tsv`**: bütün geçerli hamle dizilerinin 182 sayımı; 180'i aşağıdaki listede de var. Hamleler
  hızlı sürümünkilerle aynı; orada 487 sayımla denendiler.

Her birinin birkaç satırı, öbürlerinin hepsinin gözünden kaçan bir hatayı yakaladığı için seçildi
(aşağıda).

**Başkalarının yayımladığı hamle sayıları.** `perft-published.tsv`'de 7.888 pozisyon var, yazarlarının verdiği
sayılarla, derinlik 8'e kadar: Chess Programming Wiki'ninkiler; rok, en passant, terfi, açmaz, şah ve pat için
seçilmiş listeler (Martin Sedlak'ın, John Merlino'nun, Roman Hartmann'ın ve başkalarının), Marcel van
Kervinck'in rastgele oyunlardan pozisyonları ve 960 Chess960 pozisyonu. `sh test-all.sh --perft` bunları her
sürüme soruyor, her pozisyonu dilin hızının yettiği derinlikte: 18 dilde 4,9 milyar hamle dizisi, Elixir ve
Lua'da 105 milyon, PHP, Python ve Ruby'de 18 milyon. Yanlış yok. Stockfish 16 da aynı sayıları veriyor.

Bu dosyaların dışında her sürüm aynı türden daha büyük bir setle de denendi, hiç yanlış cevap
çıkmadı: 70.000 pozisyon (20.000'i bir hamle kuralı altında soruluyor), iki ya da üç açık piyon
çifti olan 40.868 pozisyon, her biri iki tarafı birden soran 25.000 kısa oyun ve 150 hamle sayımı.
Her sürüm 40.000 bozuk FEN'i (kesilmiş, karıştırılmış, çok uzun, başka alfabelerden harfli) aynı
biçimde okudu ya da geri çevirdi; hiçbiri çökmedi, takılmadı.

Testler de denendi. C sürümünün kodunun her yeri bilerek, tek tek bozuldu: bir işaret, bir sayı, bir
karşılaştırma. Bu 4.764 hatanın 3.886'sını buradaki dosyalar, birkaçını da daha büyük set yakalıyor.
Kalanlar orada da hiçbir cevabı değiştirmiyor: gördüğümüz kadarıyla yalnızca hıza ya da belleğe
dokunuyorlar ya da zaten bilinen bir şeye ikinci kez bakıyorlar.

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
- **Saat.** Hamle kuralının yakınında, bir mata, alışa ya da piyon hamlesine en az kaç ply kaldığının alt
  sınırı aramayı kesiyor: her taşın her kareye ne kadar çabuk varacağı ve şahın kaçış karelerini kapatmanın
  en ucuz yolu; rastlanan her şah karesi için saklanıyor.

23 dosyanın hepsini tek bir kaynaktan tek bir program yazıyor (Mateless reposunda `tools/arbiter/`);
adımlar bu yüzden hepsinde aynı. Bir şey değiştirmek için oradaki kaynağı değiştir ve
`python3 tools/arbiter/build.py` çalıştır.

2 vCPU'lu bir bulut makinesinin tek çekirdeğinde: FEN'inden okunan, iki tarafı da sorulan ve dosyayla
karşılaştırılan bir pozisyon, 270.020 Lichess pozisyonunun ortalaması (süreden kaybedilen 204.484 oyun,
gerçek oyunlardan 65.536 pozisyon); hamle kuralına yakın 498 zor pozisyon, iki taraf da sorularak,
ortalama; ve bildiğimiz en zor pozisyon: bir taraf 200.000 hamlesini bitiriyor. Programın açılması
sayılmadı; ısınması sayıldı ve çalışırken derlenen dillerde (C#, Java, JavaScript, Kotlin, Scala,
TypeScript) son iki sütunun çoğunu o tutuyor.

| dil | bir Lichess pozisyonu, µs | hamle kuralına yakın, µs | en zor pozisyon, ms |
|---|---|---|---|
| Zig | 1,31 | 32 | 39 |
| C | 1,63 | 43 | 44 |
| Rust | 1,88 | 38 | 45 |
| C++ | 2,2 | 38 | 45 |
| Nim | 2,7 | 38 | 45 |
| Crystal | 3,3 | 37 | 43 |
| Go | 3,3 | 50 | 54 |
| OCaml | 3,5 | 68 | 63 |
| Pascal | 3,5 | 54 | 50 |
| Dart | 4,6 | 62 | 63 |
| JavaScript | 7,3 | 476 | 232 |
| TypeScript | 8,6 | 523 | 269 |
| Java | 8,9 | 554 | 276 |
| Swift | 9,1 | 100 | 115 |
| Kotlin | 9,4 | 642 | 344 |
| C# | 9,9 | 318 | 220 |
| Scala | 11,6 | 741 | 321 |
| Haskell | 20 | 82 | 61 |
| Elixir | 62 | 655 | 1.148 |
| PHP | 74 | 1.528 | 1.218 |
| Lua | 85 | 938 | 862 |
| Python | 164 | 3.170 | 2.913 |
| Ruby | 195 | 3.029 | 3.221 |

Sitedeki hakemin üçüncü kademesi (150 ply ve 5.000.000 hamle, oyundan sonraki analiz için) burada yok;
motorda da yok.

## Lisans

MIT, © 2026 Cüneyt İnan. Lisans metni `LICENSE`'ta: zip'te bu dosyanın yanında, GitHub'da reponun
kökünde.

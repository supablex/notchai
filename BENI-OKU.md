# NotchAI 1.0.8

1.0.8: Gmail sekmesi varsayılan olarak Gmail’in **mobil görünümünde** açılır; dar panelde daha okunaklıdır (Ayarlar → *Gmail’i mobil görünümde aç* ile masaüstü görünüme dönülebilir). Mobil görünümde açılan e-postalar trackpad ve fare tekerleğiyle kaydırılabilir; Gmail’in “uygulamayı indir” bandı gizlenir. Gmail oturumunun zamanla düşmemesi için panel gizliyken Gmail sekmesi saatte bir ve Mac uykudan uyandığında arka planda yenilenir; okuma, yazma veya giriş sırasında yenileme yapılmaz.

1.0.7: Uygulama uzun süre açık kaldıktan sonra panelin tam ekran uygulamaların (ör. Brave tam ekran) üzerinde artık açılmaması hatası giderildi; panel artık yeniden başlatma gerekmeden kendini onarır.

1.0.6: **⌥2** paneli gösterir/gizler; üst satırdaki kaydırıcı saydamlığı ayarlar; Gmail sekmesinde gelen kutusu/okunmamış/yıldızlı, arama ve **Yaz** düğmeleri, sekmede okunmamış sayısı, e-posta bağlantılarının tarayıcıda açılması ve eklerin İndirilenler’e inmesi; uygulama gizlendikten sonra (⌥⌘H) panelin artık açılmaması hatası giderildi.

Notch’a fareyle yaklaşınca açılan, uzaklaşınca anında gizlenen kompakt macOS paneli.

Bu güncelleme **GitHub Copilot, Duck.ai ve Gmail** sekmelerini ekler. ChatGPT ve Perplexity sekmeleri, açık görünüm, panel boyutları ve fareyle açılma/gizlenme davranışı korunur. Beş sekme üst sıradadır; panel denetimleri altındaki kısa sırada bulunur.

## Güncelleme / kurulum

1. Çalışan NotchAI’nin menü simgesine sağ tıkla → **NotchAI’den çık**.
2. ZIP’i ayrı bir klasöre çıkar.
3. **Kur.command** dosyasına çift tıkla. Terminal’de **NotchAI 1.0.5** yazmalı.
4. Betik uygulamayı derler, eski uygulamayı tarihli bir yedeğe taşır, yenisini `~/Applications/NotchAI.app` konumuna kurar ve açar.

macOS 13 veya üzeri gerekir. Apple Silicon ve Intel Mac’lerde yerel derleme yapılır. Apple Command Line Tools eksikse kurulum penceresi açılır; kurulumdan sonra Kur.command dosyasını yeniden çalıştır. Yönetici parolası veya tam Xcode gerekmez. Bir hata olursa ayrıntılar **Derleme.log** dosyasında bulunur.

Bu ZIP kaynak ve kurulum paketidir. Ayarlar ve WebKit veri deposu önceki sürümle aynı uygulama kimliğini kullanır. Güncelleme bunları silmez. Sonraki açılışlarda Kur.command yerine kurulu NotchAI uygulamasını aç; istersen Ayarlar → **Mac açılınca başlat** seçeneğini etkinleştir.

## Sekmeler

| Sekme | Açılan servis | Mod |
| --- | --- | --- |
| ChatGPT | https://chatgpt.com/ | Web / Sade |
| Perplexity | https://www.perplexity.ai/ | Web / Sade |
| Copilot | https://github.com/copilot | Web |
| Duck.ai | https://duck.ai/ | Web |
| Gmail | https://mail.google.com/mail/mu/mp/ (mobil) · https://mail.google.com/mail/u/0/ (masaüstü) | Web |

Her sekme kendi web görünümünü saklar; sekme değiştirmek veya paneli gizlemek açık sayfayı yeniden oluşturmaz. Web sitelerinin kendi oturum ve bellek yönetimi geçerlidir. ChatGPT/Perplexity’de Sade seçiliyken yeni sekmelere geçersen Web görünür; geri döndüğünde Sade tercihin korunur.

**Gmail girişi:** Google, başka bir uygulamanın içine yerleştirilmiş tarayıcılardan girişi engelleyebilir. Böyle bir durumda Gmail sekmesindeki **Tarayıcıda aç** düğmesini kullan. Safari/Chrome’da açılan oturum panele aktarılmaz. Gmail sekmesi Gmail’in web görünümüdür; Gmail API entegrasyonu değildir. Copilot ve diğer sitelerin giriş/CAPTCHA desteği de ilgili servise bağlıdır. Gmail mobil görünümü için yalnızca Gmail sekmesi kendini iPhone Safari olarak tanıtır; diğer sekmelerin tarayıcı kimliği değiştirilmez. Başka tarayıcıların çerezleri alınmaz.

**Gmail oturumu:** Google oturum çerezlerini yalnızca bir Google sayfası etkinken yeniler. Bu yüzden uygulama, panel gizliyken Gmail sekmesini saatte bir ve uykudan sonra yeniler. Google güvenlik nedeniyle oturumu yine de kapatırsa (ör. şifre değişikliği, şüpheli giriş kontrolü) bir kez yeniden giriş yapman gerekir.

## Kullanım

- **Aç:** Fareyi notch’a veya ekranın üst ortasına yaklaştır; menü simgesine tıklamak da açar.
- **Gizle:** Fare panelden uzaklaşınca varsayılan olarak anında gizlenir. Uygulama ve sekmeler açık kalır. Esc veya üstteki ok da gizler.
- **Açık tut:** İğne simgesini aç. Ayarlar ve giriş pencereleri açıkken otomatik gizlenme bekler.
- **Yeni sohbet:** Sohbet sekmelerinde + düğmesini kullan. Gmail’de aynı konumdaki **Gelen kutusu** düğmesi Gmail ana sayfasına döner.
- **Kopyala:** ChatGPT/Perplexity’de **Yanıtı kopyala** son yanıtı alır. Copilot, Duck.ai ve Gmail’de istediğin metni seçip **Seçimi kopyala** düğmesine veya **⌘⇧C** kısayoluna bas. Sitenin kendi kopyalama düğmesi ve **⌘C** de kullanılabilir.
- **Yenile / tarayıcı:** Alttaki yenile ve dışarı açma düğmeleri seçili sekmeyi kullanır.
- **Tamamen çık:** Menü simgesine sağ tıkla → NotchAI’den çık.

Web metni yalnızca kopyalama düğmesine veya kısayoluna bastığında okunur. Yeni sekmelerde yalnızca seçtiğin metin kopyalanır; Gmail gelen kutusu veya e-postalar topluca okunmaz. Mobil görünümde sekmedeki okunmamış sayısı, Gmail sayfasının içinden Gmail’in kendi Atom akışından yalnızca sayı olarak alınır; e-posta içerikleri uygulamaya aktarılmaz.

Panelin varsayılan boyutu **520 × 460**, Sade mod yazısı **13 punto**, web ölçeği **%85**. Ayarlar’dan 460 × 420 veya 600 × 560 seçilebilir. Otomatik gizlenme için iğne kapalı ve gizlenme gecikmesi **Anında** olmalıdır. Sitelerin kendi tema ayarları uygulamanın açık görünümünden bağımsız olabilir.

## Sade sohbet ve veriler

Sade mod yalnızca ChatGPT/OpenAI ve Perplexity içindir. Ayarlar’a ilgili API anahtarını ekle. Web hesabı aboneliği ile API kullanımı ayrı ürünlerdir; API çağrıları ücretli olabilir. Bu güncelleme yeni servisler için API anahtarı istemez ve onları mevcut API uç noktalarına yönlendirmez.

API anahtarları macOS Anahtar Zinciri’nde saklanır. Sade sohbetler varsayılan olarak bellektedir. Geçmişi saklama seçeneği açıksa son 100 mesaj `~/Library/Application Support/NotchAI/history.json` dosyasına kullanıcıya özel izinlerle yazılır; dosya şifrelenmez. Web oturumları WebKit’in kalıcı deposundadır. Uygulamanın ayrı bir sunucusu veya telemetrisi yoktur; ziyaret edilen sitelerin veri politikaları geçerlidir.

## Doğrulama

Bu sürüm macOS üzerinde derlenerek kontrol edilmiştir. Ayrıntılı sonuç ve kapsam **Dogrulama.md** dosyasındadır. Gerçek hesapla Copilot/Gmail girişi ve e-posta işlemleri denenmemiştir. **Tests/Mac-Kontrol.md** kullanıcı cihazındaki kontrolleri listeler. **Onizleme.html** yalnızca yerel arayüz taslağıdır; gerçek servislere bağlı değildir.

## Resmî servis kaynakları

- [GitHub Copilot Chat](https://docs.github.com/en/copilot/how-tos/copilot-on-github/chat-with-copilot/chat-in-github)
- [Duck.ai](https://duckduckgo.com/duckduckgo-help-pages/privacy-pro/duck-ai/do-i-need-to-install-anything-to-start-using-duckai)
- [Gmail’e giriş](https://support.google.com/mail/answer/8494?hl=en)
- [Google’ın desteklenen tarayıcılarla giriş açıklaması](https://support.google.com/accounts/answer/7675428)

NotchAI bu servisler tarafından yayımlanan resmî bir uygulama değildir.

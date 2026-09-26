# NotchAI 1.0.5 · Doğrulama kaydı

Tarih: 22 Eylül 2026. Ortam: macOS 26.6.2, Apple Silicon arm64, Swift 6.4 ve macOS 27 SDK. Uygulama Swift 5 dil modu ve macOS 13 minimum hedefiyle derlendi.

## Tamamlanan kontroller

- **68 çekirdek kontrolü geçti.** Eski akış, sohbet bağlamı, Unicode ve notch geometrisi kontrollerine ek olarak beş sağlayıcının kalıcı kimlikleri, HTTPS/alan adı sınırları ve web servislerinin API akışına girememesi doğrulandı.
- **21 mod/API koruması kontrolü geçti.** Ayrı bir test tercih deposunda yeni sekmelerin Web kullanması, Sade tercihinin korunması ve desteklenmeyen gönderimin API ayarlarını açmadan durması doğrulandı.
- **26 seçili metin kopyalama kontrolü geçti.** Testler gerçek `Resources/copy-response.js` dosyasını çalıştırır. Copilot, Duck.ai ve Gmail dallarının yalnızca seçim okuduğu, sayfa sorgulamadığı, seçim yokken boş döndüğü ve sahte alan adlarını reddettiği doğrulandı.
- **Tam macOS uygulama derlemesi geçti.** AppKit, SwiftUI, WebKit, CoreGraphics, Security ve ServiceManagement ile optimize edilmiş arm64 uygulama üretildi.
- Derlenen uygulamanın plist kontrolü, yerel ad-hoc imzalama ve `codesign --verify --strict` kontrolü geçti. Bu, Apple noter onayı değildir.
- `Kur.command` Bash sözdizimi, `copy-response.js` ve `Onizleme.html` içindeki JavaScript sözdizimi kontrolü geçti.
- Bağımsız kaynak incelemesinde önemli bir doğruluk veya regresyon sorunu bulunmadı. Fareyi izleme, pencere boyutu ve anında gizleme kodu korunmuştur; PanelController değişikliği kopyalama işleminin etkin moda yönlendirilmesiyle sınırlıdır.

## Derleme uyumluluğu

Bu Mac’te varsayılan SDK’nın yeni `State` makrosu, Command Line Tools paketinde bulunmayan bir eklentiye yöneliyordu. Ayarlar ekranında aynı `SwiftUI.State<Value>` özellik sarmalayıcısını kullanan `ViewState` tür takma adıyla isim çakışması giderildi. Ayarların başlangıç değerleri ve bağlamaları değiştirilmedi. WebKit varsayılan veri deposunun oluşturulması da ana aktör içindeki başlatıcı gövdesine alındı. Son derleme uyarı veya hata vermedi.

## Tamamlanamayan WebKit testi

`Tests/TabTests.swift` başarıyla derlendi; mod/API koruması bölümü `PASS: 21 mode/native guard checks` çıktısı verdi. Sonraki yerel WebKit örnek sayfa kontrolü `FAIL: chatgpt renders local fixture HTML` hatasıyla durdu. Çıktıda LaunchServices sandbox extension oluşturma hataları da vardı. Dosya tabanlı örnek yerine about:blank örneğiyle tekrarlandığında da bu bölüm geçmedi. Bu nedenle WebKit DOM/sayfa durumu ve gerçek SwiftUI ekran görüntüsü kontrolleri başarılı sayılmadı; PNG üretilmedi. Kişisel hesap, çerez veya pano kullanılmadı.

## Kapsam dışında kalanlar

- Gerçek hesaplarla ChatGPT, Perplexity, GitHub Copilot veya Gmail oturum açma, CAPTCHA ve e-posta işlemleri denenmedi. Gerçek API isteği yapılmadı.
- Google gömülü tarayıcıdan girişi engelleyebilir. Gmail sekmesinde normal tarayıcıya geçiş düğmesi vardır; normal tarayıcı oturumu WebKit’e aktarılmaz.
- Fiziksel fare/notch, çoklu ekran, tam ekran, uyku/uyanma ve başlangıç öğesi davranışları kullanıcı etkileşimiyle yeniden sınanmadı. Kaynak davranışı ve geometrinin otomatik kontrolleri korunmuştur.
- Intel Mac üzerinde derleme veya çalışma ayrıca denenmedi; kurulum betiği çalıştığı Mac’in mimarisini hedefler.
- `Onizleme.html` dosyasının Browser ile görsel kontrolü, yerel dosya URL’si erişim politikası nedeniyle engellendi. Bu kontrol başarılı sayılmadı. JavaScript sözdizimi kontrolü geçti; dosya yalnızca bir arayüz taslağıdır.

## Kontrolleri yeniden çalıştırma

`Kur.command` kurulumdan önce 68 çekirdek kontrolünü çalıştırır ve uygulamayı derler. Node.js bulunan bir ortamda `node Tests/SelectionTests.cjs` seçili metin kopyalama kontrollerini çalıştırır. Gerçek cihaz kullanım listesi `Tests/Mac-Kontrol.md` dosyasındadır.

## Dağıtım paketi

ZIP içeriği kaynaklarla bayt düzeyinde karşılaştırıldı; arşiv bütünlüğü, 1.0.5 sürüm bilgileri ve Kur.command çalıştırma izni doğrulandı. Test derlemeleri, modül önbellekleri ve kişisel günlükler pakete dahil değildir.

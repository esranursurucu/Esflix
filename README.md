 #Esflix

TMDB API kullanarak film ve dizileri listelemeye, aramaya, fragman izlemeye ve kişisel listeler oluşturmaya yarayan SwiftUI uygulaması. 
iOS, iPadOS ve macOS üzerinde çalışır.

  ## Özellikler

- Popüler, trend, en yüksek puanlı ve türe göre filtrelenmiş film/dizi listeleri
- Kategori listeleri, ızgara görünümü ve arama ekranında sayfalama (pagination)
- Debounce ve görev iptali destekli anlık arama
- Yapım detayları, oyuncu kadrosu, benzer içerikler ve uygulama içi fragman oynatıcı
- Türkçe özet veya fragman bulunmadığında İngilizce içeriğe otomatik geçiş
- Favoriler ve izleme listesi için yerel kayıt (UserDefaults)
- Bağlantı kesildiğinde çevrimdışı durum uyarısı

  ##Teknik Yapı

- **Dil ve Arayüz:** Swift 6, SwiftUI, WebKit (`WKWebView`)
- **Mimari:** MVVM, protokol tabanlı bağımlılık enjeksiyonu
- **Ağ ve Eşzamanlılık:** `URLSession` (`async/await`), `withTaskGroup` ile eşzamanlı istek sınırı, `NWPathMonitor`
- **Önbellekleme:** `NSCache` tabanlı özel görsel yükleyici
- **Veri Saklama:** `Codable`, `UserDefaults`

  ##Kurulum

1. Depoyu klonlayın ve `Esflix.xcodeproj` dosyasını Xcode ile açın.
2. [TMDB](https://www.themoviedb.org/settings/api) üzerinden ücretsiz bir API anahtarı edinin.
3. Proje içine yerel bir `Secrets.plist` dosyası ekleyip anahtarınızı tanımlayın (API anahtarı güvenlik nedeniyle depoya dahil edilmemiştir).
4. Bir simülatör veya fiziksel cihaz seçerek projeyi çalıştırın.

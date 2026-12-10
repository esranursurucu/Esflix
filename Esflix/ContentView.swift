import SwiftUI
import WebKit
import Combine
import Network

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#endif

// MARK: - API Anahtarı & Yapılandırma
nonisolated enum Secrets {
    // Yeni TMDB API anahtarını buraya yapıştır (GitHub'a atmadan önce gizlemeyi unutma!)
    static let tmdbAPIKey = "BURAYA_TMDB_API_ANAHTARINI_YAZ"
}

nonisolated enum AppConfig {
    static var tmdbAPIKey: String {
        if let key = Bundle.main.object(forInfoDictionaryKey: "TMDB_API_KEY") as? String,
           isValidKey(key) {
            return key
        }
        if let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
           let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let key = plist["TMDB_API_KEY"] as? String,
           isValidKey(key) {
            return key
        }
        if let envKey = ProcessInfo.processInfo.environment["TMDB_API_KEY"],
           isValidKey(envKey) {
            return envKey
        }
        return Secrets.tmdbAPIKey
    }
    
    static func isValidKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.contains("BURAYA_")
    }
}

// MARK: - Ortak Film & Dizi Modelleri
nonisolated enum MediaType: String, Codable, Hashable, Sendable {
    case movie
    case tv
    
    var displayName: String {
        self == .movie ? "Filmler" : "Diziler"
    }
    
    var apiPath: String {
        self == .movie ? "movie" : "tv"
    }
}

nonisolated struct MediaResponse: Codable, Sendable {
    let page: Int?
    let totalPages: Int?
    let results: [MediaItem]
    
    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
    }
}

nonisolated struct MediaItem: Identifiable, Codable, Hashable, Sendable {
    let tmdbId: Int
    let title: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double
    let releaseDate: String?
    let genreIds: [Int]?
    var mediaType: MediaType
    
    var id: String { "\(mediaType.rawValue)_\(tmdbId)" }
    
    init(
        tmdbId: Int,
        title: String,
        overview: String = "",
        posterPath: String? = nil,
        backdropPath: String? = nil,
        voteAverage: Double = 0.0,
        releaseDate: String? = nil,
        genreIds: [Int]? = nil,
        mediaType: MediaType = .movie
    ) {
        self.tmdbId = tmdbId
        self.title = title
        self.overview = overview
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.voteAverage = voteAverage
        self.releaseDate = releaseDate
        self.genreIds = genreIds
        self.mediaType = mediaType
    }
    
    enum CodingKeys: String, CodingKey {
        case tmdbId = "id"
        case title, name, overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case genreIds = "genre_ids"
        case mediaType = "media_type"
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.tmdbId = try c.decode(Int.self, forKey: .tmdbId)
        let movieTitle = try c.decodeIfPresent(String.self, forKey: .title)
        let tvName = try c.decodeIfPresent(String.self, forKey: .name)
        self.title = movieTitle ?? tvName ?? "İsimsiz"
        self.overview = try c.decodeIfPresent(String.self, forKey: .overview) ?? ""
        self.posterPath = try c.decodeIfPresent(String.self, forKey: .posterPath)
        self.backdropPath = try c.decodeIfPresent(String.self, forKey: .backdropPath)
        self.voteAverage = try c.decodeIfPresent(Double.self, forKey: .voteAverage) ?? 0.0
        let movieDate = try c.decodeIfPresent(String.self, forKey: .releaseDate)
        let tvDate = try c.decodeIfPresent(String.self, forKey: .firstAirDate)
        self.releaseDate = movieDate ?? tvDate
        self.genreIds = try c.decodeIfPresent([Int].self, forKey: .genreIds)
        if let rawType = try c.decodeIfPresent(String.self, forKey: .mediaType),
           let parsed = MediaType(rawValue: rawType) {
            self.mediaType = parsed
        } else {
            self.mediaType = (tvName != nil && movieTitle == nil) ? .tv : .movie
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tmdbId, forKey: .tmdbId)
        try c.encode(title, forKey: .title)
        try c.encode(overview, forKey: .overview)
        try c.encodeIfPresent(posterPath, forKey: .posterPath)
        try c.encodeIfPresent(backdropPath, forKey: .backdropPath)
        try c.encode(voteAverage, forKey: .voteAverage)
        try c.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try c.encodeIfPresent(genreIds, forKey: .genreIds)
        try c.encode(mediaType.rawValue, forKey: .mediaType)
    }
    
    var posterURL: URL? {
        guard let posterPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(posterPath)")
    }
    
    var backdropURL: URL? {
        guard let backdropPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w1280\(backdropPath)")
    }
    
    var yearText: String {
        guard let releaseDate, releaseDate.count >= 4 else { return "—" }
        return String(releaseDate.prefix(4))
    }
    
    var ratingText: String {
        String(format: "%.1f", voteAverage)
    }
    
    var primaryGenreName: String {
        guard let firstId = genreIds?.first else {
            return mediaType == .tv ? "Dizi" : "Film"
        }
        switch firstId {
        case 28: return "Aksiyon"
        case 12: return "Macera"
        case 16: return "Animasyon"
        case 35: return "Komedi"
        case 80: return "Suç"
        case 99: return "Belgesel"
        case 18: return "Dram"
        case 10751: return "Aile"
        case 14: return "Fantastik"
        case 27: return "Korku"
        case 9648: return "Gizem"
        case 10749: return "Romantik"
        case 878: return "Bilim Kurgu"
        case 53: return "Gerilim"
        case 10759: return "Aksiyon & Macera"
        case 10765: return "Bilim Kurgu & Fantastik"
        default: return mediaType == .tv ? "Dizi" : "Film"
        }
    }
}

nonisolated struct SavedMediaEntry: Codable, Hashable, Sendable {
    let item: MediaItem
    let addedAt: Date
}

nonisolated struct MediaGenre: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
}

nonisolated struct CastMember: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
    
    enum CodingKeys: String, CodingKey {
        case id, name, character
        case profilePath = "profile_path"
    }
    
    var profileURL: URL? {
        guard let profilePath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(profilePath)")
    }
}

nonisolated struct CreditsResponse: Codable, Sendable {
    let cast: [CastMember]
}

nonisolated struct MediaDetailResponse: Codable, Sendable {
    let id: Int
    let overview: String?
    let runtime: Int?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let genres: [MediaGenre]?
    let credits: CreditsResponse?
    let similar: MediaResponse?
    
    enum CodingKeys: String, CodingKey {
        case id, overview, runtime, genres, credits, similar
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
    }
    
    var durationText: String? {
        if let seasons = numberOfSeasons, seasons > 0 {
            if let episodes = numberOfEpisodes, episodes > 0 {
                return "\(seasons) Sezon • \(episodes) Bölüm"
            }
            return "\(seasons) Sezon"
        }
        guard let runtime, runtime > 0 else { return nil }
        let hours = runtime / 60
        let minutes = runtime % 60
        return hours > 0 ? "\(hours)s \(minutes)dk" : "\(minutes)dk"
    }
}

nonisolated struct VideoResponse: Codable, Sendable {
    let results: [MediaVideo]
}

nonisolated struct MediaVideo: Codable, Identifiable, Sendable {
    let id: String
    let key: String
    let site: String
    let type: String
}

nonisolated enum CategoryEndpoint: Hashable, Sendable {
    case popular
    case trending
    case topRated
    case nowPlaying
    case upcoming
    case turkish
    case genre(Int)
}

nonisolated struct MediaCategory: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let sectionTitle: String
    let endpoint: CategoryEndpoint
    let mediaType: MediaType
}

nonisolated struct MediaSection: Identifiable, Sendable {
    var id: String { "\(category.mediaType.rawValue)_\(category.id)" }
    let category: MediaCategory
    var items: [MediaItem]
    var currentPage: Int
    var totalPages: Int
    var isLoadingMore: Bool = false
    
    var hasMore: Bool { currentPage < min(totalPages, 25) }
}

// MARK: - Ağ Hata Yönetimi & TMDB İstemcisi (Protocol DI)
nonisolated enum NetworkError: LocalizedError, Sendable {
    case missingAPIKey
    case invalidURL
    case unauthorized
    case rateLimited
    case serverError(statusCode: Int)
    case decodingFailed
    case noInternet
    case unknown
    
    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "TMDB API anahtarı tanımlı değil. Kodun en üstündeki Secrets alanını doldur."
        case .invalidURL:
            return "Geçersiz istek adresi oluşturuldu."
        case .unauthorized:
            return "API anahtarı geçersiz veya yetkisiz (HTTP 401)."
        case .rateLimited:
            return "Çok fazla istek gönderildi. Lütfen birkaç saniye sonra tekrar dene."
        case .serverError(let code):
            return "Sunucu hatası oluştu (HTTP \(code))."
        case .decodingFailed:
            return "Sunucudan gelen veri okunamadı."
        case .noInternet:
            return "İnternet bağlantısı yok. Bağlantını kontrol edip tekrar dene."
        case .unknown:
            return "Beklenmeyen bir ağ hatası oluştu."
        }
    }
}

protocol TMDBClientProtocol: Sendable {
    func fetchCategory(_ category: MediaCategory, page: Int) async throws -> MediaResponse
    func searchMedia(query: String, mediaType: MediaType, page: Int) async throws -> MediaResponse
    func fetchDetails(for item: MediaItem) async throws -> (detail: MediaDetailResponse, fallbackOverview: String?)
    func fetchTrailerKey(for item: MediaItem) async throws -> String?
}

nonisolated final class TMDBClient: TMDBClientProtocol, Sendable {
    private let session: URLSession
    private let apiKey: String
    private let baseURL = "https://api.themoviedb.org/3"
    
    init(
        session: URLSession = .shared,
        apiKey: String = AppConfig.tmdbAPIKey
    ) {
        self.session = session
        self.apiKey = apiKey
    }
    
    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard AppConfig.isValidKey(apiKey) else {
            throw NetworkError.missingAPIKey
        }
        var components = URLComponents(string: "\(baseURL)\(path)")
        var items = [URLQueryItem(name: "api_key", value: apiKey)]
        items.append(contentsOf: queryItems)
        components?.queryItems = items
        guard let url = components?.url else {
            throw NetworkError.invalidURL
        }
        return url
    }
    
    private func request<T: Decodable>(_ url: URL) async throws -> T {
        let data: Data
        let response: URLResponse
        
        do {
            (data, response) = try await session.data(from: url)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            throw NetworkError.noInternet
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw NetworkError.unknown
        }
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.unknown
        }
        
        switch httpResponse.statusCode {
        case 200...299:
            break
        case 401:
            throw NetworkError.unauthorized
        case 429:
            throw NetworkError.rateLimited
        default:
            throw NetworkError.serverError(statusCode: httpResponse.statusCode)
        }
        
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw NetworkError.decodingFailed
        }
    }
    
    func fetchCategory(_ category: MediaCategory, page: Int) async throws -> MediaResponse {
        let typePath = category.mediaType.apiPath
        let pageItem = URLQueryItem(name: "page", value: String(page))
        let langItem = URLQueryItem(name: "language", value: "tr-TR")
        
        let url: URL
        switch category.endpoint {
        case .popular:
            url = try makeURL(path: "/\(typePath)/popular", queryItems: [langItem, pageItem])
        case .trending:
            url = try makeURL(path: "/trending/\(typePath)/week", queryItems: [langItem, pageItem])
        case .topRated:
            url = try makeURL(path: "/\(typePath)/top_rated", queryItems: [langItem, pageItem])
        case .nowPlaying:
            let path = category.mediaType == .movie ? "/movie/now_playing" : "/tv/on_the_air"
            url = try makeURL(path: path, queryItems: [langItem, pageItem])
        case .upcoming:
            url = try makeURL(path: "/movie/upcoming", queryItems: [langItem, pageItem])
        case .turkish:
            url = try makeURL(
                path: "/discover/\(typePath)",
                queryItems: [
                    langItem,
                    URLQueryItem(name: "sort_by", value: "popularity.desc"),
                    URLQueryItem(name: "with_original_language", value: "tr"),
                    pageItem
                ]
            )
        case .genre(let genreId):
            url = try makeURL(
                path: "/discover/\(typePath)",
                queryItems: [
                    langItem,
                    URLQueryItem(name: "sort_by", value: "popularity.desc"),
                    URLQueryItem(name: "with_genres", value: String(genreId)),
                    pageItem
                ]
            )
        }
        
        let decoded: MediaResponse = try await request(url)
        let normalized = decoded.results.map { item -> MediaItem in
            var copy = item
            copy.mediaType = category.mediaType
            return copy
        }
        return MediaResponse(page: decoded.page, totalPages: decoded.totalPages, results: normalized)
    }
    
    func searchMedia(query: String, mediaType: MediaType, page: Int) async throws -> MediaResponse {
        let url = try makeURL(
            path: "/search/\(mediaType.apiPath)",
            queryItems: [
                URLQueryItem(name: "language", value: "tr-TR"),
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        let decoded: MediaResponse = try await request(url)
        let normalized = decoded.results.map { item -> MediaItem in
            var copy = item
            copy.mediaType = mediaType
            return copy
        }
        return MediaResponse(page: decoded.page, totalPages: decoded.totalPages, results: normalized)
    }
    
    func fetchDetails(for item: MediaItem) async throws -> (detail: MediaDetailResponse, fallbackOverview: String?) {
        let typePath = item.mediaType.apiPath
        let trURL = try makeURL(
            path: "/\(typePath)/\(item.tmdbId)",
            queryItems: [
                URLQueryItem(name: "language", value: "tr-TR"),
                URLQueryItem(name: "append_to_response", value: "credits,similar")
            ]
        )
        
        let detail: MediaDetailResponse = try await request(trURL)
        var fallbackOverview: String?
        
        if (detail.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let enURL = try? makeURL(
                path: "/\(typePath)/\(item.tmdbId)",
                queryItems: [URLQueryItem(name: "language", value: "en-US")]
            ),
               let enDetail: MediaDetailResponse = try? await request(enURL),
               let enOverview = enDetail.overview,
               !enOverview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fallbackOverview = enOverview
            }
        }
        
        return (detail, fallbackOverview)
    }
    
    func fetchTrailerKey(for item: MediaItem) async throws -> String? {
        let typePath = item.mediaType.apiPath
        for lang in ["tr-TR", "en-US"] {
            let url = try makeURL(
                path: "/\(typePath)/\(item.tmdbId)/videos",
                queryItems: [URLQueryItem(name: "language", value: lang)]
            )
            do {
                let decoded: VideoResponse = try await request(url)
                let youtubeVideos = decoded.results.filter { $0.site.lowercased() == "youtube" }
                
                if let trailer = youtubeVideos.first(where: { $0.type == "Trailer" }) {
                    return trailer.key
                }
                if let teaser = youtubeVideos.first(where: { $0.type == "Teaser" }) {
                    return teaser.key
                }
                if let anyVideo = youtubeVideos.first {
                    return anyVideo.key
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }
        return nil
    }
}

// MARK: - Anlık İnternet Bağlantı İzleyici
@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var isConnected = true
    
    private nonisolated let monitor = NWPathMonitor()
    private nonisolated let queue = DispatchQueue(label: "com.esflix.network.monitor")
    
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                self?.isConnected = connected
            }
        }
        monitor.start(queue: queue)
    }
    
    deinit {
        monitor.cancel()
    }
}

// MARK: - Kalıcı Favoriler & İzleme Listesi (En Yeni En Üstte + v2 Geçişli)
@MainActor
final class FavoritesStore: ObservableObject {
    @Published private(set) var favorites: [String: SavedMediaEntry] = [:]
    @Published private(set) var watchlist: [String: SavedMediaEntry] = [:]
    
    private let userDefaults: UserDefaults
    private let favoritesKey = "esflix_saved_favorites_v3"
    private let watchlistKey = "esflix_saved_watchlist_v3"
    private let legacyFavoritesKey = "esflix_saved_favorites_v2"
    private let legacyWatchlistKey = "esflix_saved_watchlist_v2"
    
    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        load()
    }
    
    var sortedFavorites: [MediaItem] {
        favorites.values
            .sorted { $0.addedAt > $1.addedAt }
            .map(\.item)
    }
    
    var sortedWatchlist: [MediaItem] {
        watchlist.values
            .sorted { $0.addedAt > $1.addedAt }
            .map(\.item)
    }
    
    func isFavorite(_ item: MediaItem) -> Bool {
        favorites[item.id] != nil
    }
    
    func isInWatchlist(_ item: MediaItem) -> Bool {
        watchlist[item.id] != nil
    }
    
    func toggleFavorite(_ item: MediaItem, now: Date = Date()) {
        if favorites[item.id] != nil {
            favorites.removeValue(forKey: item.id)
        } else {
            favorites[item.id] = SavedMediaEntry(item: item, addedAt: now)
        }
        save(dictionary: favorites, forKey: favoritesKey)
    }
    
    func toggleWatchlist(_ item: MediaItem, now: Date = Date()) {
        if watchlist[item.id] != nil {
            watchlist.removeValue(forKey: item.id)
        } else {
            watchlist[item.id] = SavedMediaEntry(item: item, addedAt: now)
        }
        save(dictionary: watchlist, forKey: watchlistKey)
    }
    
    private func save(dictionary: [String: SavedMediaEntry], forKey key: String) {
        do {
            let data = try JSONEncoder().encode(Array(dictionary.values))
            userDefaults.set(data, forKey: key)
        } catch {
            print("Kayıt hatası (\(key)): \(error.localizedDescription)")
        }
    }
    
    private func load() {
        self.favorites = loadEntries(key: favoritesKey, legacyKey: legacyFavoritesKey)
        self.watchlist = loadEntries(key: watchlistKey, legacyKey: legacyWatchlistKey)
    }
    
    private func loadEntries(key: String, legacyKey: String) -> [String: SavedMediaEntry] {
        if let data = userDefaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SavedMediaEntry].self, from: data) {
            return Dictionary(uniqueKeysWithValues: decoded.map { ($0.item.id, $0) })
        }
        if let legacyData = userDefaults.data(forKey: legacyKey),
           let decoded = try? JSONDecoder().decode([MediaItem].self, from: legacyData) {
            let migrated = decoded.map { SavedMediaEntry(item: $0, addedAt: Date()) }
            let dict = Dictionary(uniqueKeysWithValues: migrated.map { ($0.item.id, $0) })
            save(dictionary: dict, forKey: key)
            return dict
        }
        return [:]
    }
}

// MARK: - Keşfet ViewModel (4 Eşzamanlı İstek Limiti + Sonsuz Kaydırma + Arama)
@MainActor
final class DiscoverViewModel: ObservableObject {
    @Published private(set) var movieSections: [MediaSection] = []
    @Published private(set) var tvSections: [MediaSection] = []
    @Published private(set) var searchResults: [MediaItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isSearchingAPI = false
    @Published private(set) var isLoadingMoreSearch = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var searchError: String?
    
    private let client: any TMDBClientProtocol
    private var searchPage = 1
    private var searchTotalPages = 1
    private var lastSearchQuery = ""
    private var activeSearchID = UUID()
    
    let movieCategories: [MediaCategory] = [
        MediaCategory(id: 0, name: "Tümü", sectionTitle: "Popüler Filmler", endpoint: .popular, mediaType: .movie),
        MediaCategory(id: 1, name: "Trendler", sectionTitle: "Haftanın Trend Filmleri", endpoint: .trending, mediaType: .movie),
        MediaCategory(id: 2, name: "En İyiler", sectionTitle: "En Yüksek Puanlı Filmler", endpoint: .topRated, mediaType: .movie),
        MediaCategory(id: 3, name: "Vizyonda", sectionTitle: "Vizyondaki Filmler", endpoint: .nowPlaying, mediaType: .movie),
        MediaCategory(id: 4, name: "Yakında", sectionTitle: "Yakında Gelecekler", endpoint: .upcoming, mediaType: .movie),
        MediaCategory(id: 5, name: "Yerli", sectionTitle: "Yerli Filmler", endpoint: .turkish, mediaType: .movie),
        MediaCategory(id: 6, name: "Bilim Kurgu", sectionTitle: "Bilim Kurgu Filmleri", endpoint: .genre(878), mediaType: .movie),
        MediaCategory(id: 7, name: "Aksiyon", sectionTitle: "Aksiyon Filmleri", endpoint: .genre(28), mediaType: .movie),
        MediaCategory(id: 8, name: "Dram", sectionTitle: "Dram Filmleri", endpoint: .genre(18), mediaType: .movie),
        MediaCategory(id: 9, name: "Komedi", sectionTitle: "Komedi Filmleri", endpoint: .genre(35), mediaType: .movie),
        MediaCategory(id: 10, name: "Animasyon", sectionTitle: "Animasyon Filmleri", endpoint: .genre(16), mediaType: .movie),
        MediaCategory(id: 11, name: "Korku", sectionTitle: "Korku Filmleri", endpoint: .genre(27), mediaType: .movie),
        MediaCategory(id: 12, name: "Gerilim", sectionTitle: "Gerilim Filmleri", endpoint: .genre(53), mediaType: .movie),
        MediaCategory(id: 13, name: "Romantik", sectionTitle: "Romantik Filmler", endpoint: .genre(10749), mediaType: .movie),
        MediaCategory(id: 14, name: "Fantastik", sectionTitle: "Fantastik Filmler", endpoint: .genre(14), mediaType: .movie),
        MediaCategory(id: 15, name: "Suç", sectionTitle: "Suç Filmleri", endpoint: .genre(80), mediaType: .movie),
        MediaCategory(id: 16, name: "Macera", sectionTitle: "Macera Filmleri", endpoint: .genre(12), mediaType: .movie),
        MediaCategory(id: 17, name: "Belgesel", sectionTitle: "Belgeseller", endpoint: .genre(99), mediaType: .movie)
    ]
    
    let tvCategories: [MediaCategory] = [
        MediaCategory(id: 0, name: "Tümü", sectionTitle: "Popüler Diziler", endpoint: .popular, mediaType: .tv),
        MediaCategory(id: 1, name: "Trendler", sectionTitle: "Haftanın Trend Dizileri", endpoint: .trending, mediaType: .tv),
        MediaCategory(id: 2, name: "En İyiler", sectionTitle: "En Yüksek Puanlı Diziler", endpoint: .topRated, mediaType: .tv),
        MediaCategory(id: 3, name: "Yayında", sectionTitle: "Şu An Yayındaki Diziler", endpoint: .nowPlaying, mediaType: .tv),
        MediaCategory(id: 4, name: "Yerli", sectionTitle: "Yerli Diziler", endpoint: .turkish, mediaType: .tv),
        MediaCategory(id: 5, name: "Bilim Kurgu", sectionTitle: "Bilim Kurgu & Fantastik Diziler", endpoint: .genre(10765), mediaType: .tv),
        MediaCategory(id: 6, name: "Aksiyon", sectionTitle: "Aksiyon & Macera Dizileri", endpoint: .genre(10759), mediaType: .tv),
        MediaCategory(id: 7, name: "Dram", sectionTitle: "Dram Dizileri", endpoint: .genre(18), mediaType: .tv),
        MediaCategory(id: 8, name: "Komedi", sectionTitle: "Komedi Dizileri", endpoint: .genre(35), mediaType: .tv),
        MediaCategory(id: 9, name: "Animasyon", sectionTitle: "Animasyon Dizileri", endpoint: .genre(16), mediaType: .tv),
        MediaCategory(id: 10, name: "Suç", sectionTitle: "Suç Dizileri", endpoint: .genre(80), mediaType: .tv),
        MediaCategory(id: 11, name: "Gizem", sectionTitle: "Gizem Dizileri", endpoint: .genre(9648), mediaType: .tv),
        MediaCategory(id: 12, name: "Belgesel", sectionTitle: "Belgesel Diziler", endpoint: .genre(99), mediaType: .tv)
    ]
    
    init(client: any TMDBClientProtocol = TMDBClient()) {
        self.client = client
    }
    
    func categories(for type: MediaType) -> [MediaCategory] {
        type == .movie ? movieCategories : tvCategories
    }
    
    func sections(for type: MediaType) -> [MediaSection] {
        type == .movie ? movieSections : tvSections
    }
    
    func loadSections(for mediaType: MediaType, forceReload: Bool = false) async {
        if !forceReload && !sections(for: mediaType).isEmpty { return }
        
        isLoading = true
        errorMessage = nil
        
        let targetCategories = categories(for: mediaType)
        let client = self.client
        var loadedSections: [MediaSection] = []
        var firstError: Error?
        
        await withTaskGroup(of: Result<MediaSection, Error>.self) { group in
            let maxConcurrentRequests = 4
            var nextIndex = 0
            
            while nextIndex < min(maxConcurrentRequests, targetCategories.count) {
                let category = targetCategories[nextIndex]
                nextIndex += 1
                group.addTask {
                    do {
                        let response = try await client.fetchCategory(category, page: 1)
                        let section = MediaSection(
                            category: category,
                            items: response.results,
                            currentPage: 1,
                            totalPages: response.totalPages ?? 1
                        )
                        return .success(section)
                    } catch {
                        return .failure(error)
                    }
                }
            }
            
            for await result in group {
                switch result {
                case .success(let section):
                    loadedSections.append(section)
                case .failure(let error):
                    if firstError == nil {
                        firstError = error
                    }
                }
                
                if nextIndex < targetCategories.count {
                    let category = targetCategories[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        do {
                            let response = try await client.fetchCategory(category, page: 1)
                            let section = MediaSection(
                                category: category,
                                items: response.results,
                                currentPage: 1,
                                totalPages: response.totalPages ?? 1
                            )
                            return .success(section)
                        } catch {
                            return .failure(error)
                        }
                    }
                }
            }
        }
        
        if loadedSections.isEmpty {
            errorMessage = firstError?.localizedDescription ?? "İçerikler yüklenemedi. İnternet bağlantını kontrol et."
        } else {
            let sorted = loadedSections.sorted { $0.category.id < $1.category.id }
            updateSections(sorted, for: mediaType)
        }
        
        isLoading = false
    }
    
    func loadMore(for sectionId: String, mediaType: MediaType) async {
        var list = sections(for: mediaType)
        guard let index = list.firstIndex(where: { $0.id == sectionId }) else { return }
        guard !list[index].isLoadingMore, list[index].hasMore else { return }
        
        let nextPage = list[index].currentPage + 1
        let category = list[index].category
        
        list[index].isLoadingMore = true
        updateSections(list, for: mediaType)
        
        do {
            let response = try await client.fetchCategory(category, page: nextPage)
            var latestList = sections(for: mediaType)
            if let latestIndex = latestList.firstIndex(where: { $0.id == sectionId }) {
                let existingIds = Set(latestList[latestIndex].items.map(\.id))
                let uniqueNew = response.results.filter { !existingIds.contains($0.id) }
                latestList[latestIndex].items.append(contentsOf: uniqueNew)
                latestList[latestIndex].currentPage = nextPage
                latestList[latestIndex].totalPages = response.totalPages ?? latestList[latestIndex].totalPages
                latestList[latestIndex].isLoadingMore = false
                updateSections(latestList, for: mediaType)
            }
        } catch {
            var latestList = sections(for: mediaType)
            if let latestIndex = latestList.firstIndex(where: { $0.id == sectionId }) {
                latestList[latestIndex].isLoadingMore = false
                updateSections(latestList, for: mediaType)
            }
        }
    }
    
    func clearSearch() {
        activeSearchID = UUID()
        searchResults = []
        searchError = nil
        searchPage = 1
        searchTotalPages = 1
        lastSearchQuery = ""
        isSearchingAPI = false
    }
    
    func searchMedia(query: String, mediaType: MediaType) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearSearch()
            return
        }
        
        let requestID = UUID()
        activeSearchID = requestID
        lastSearchQuery = trimmed
        isSearchingAPI = true
        searchError = nil
        
        defer {
            if activeSearchID == requestID {
                isSearchingAPI = false
            }
        }
        
        do {
            let response = try await client.searchMedia(query: trimmed, mediaType: mediaType, page: 1)
            guard !Task.isCancelled, activeSearchID == requestID else { return }
            self.searchResults = response.results
            self.searchPage = 1
            self.searchTotalPages = response.totalPages ?? 1
        } catch is CancellationError {
            return
        } catch {
            guard activeSearchID == requestID else { return }
            self.searchResults = []
            self.searchError = error.localizedDescription
        }
    }
    
    func loadMoreSearch(mediaType: MediaType) async {
        guard !isLoadingMoreSearch,
              searchPage < min(searchTotalPages, 20),
              !lastSearchQuery.isEmpty else { return }
        
        isLoadingMoreSearch = true
        let nextPage = searchPage + 1
        let querySnapshot = lastSearchQuery
        
        defer { isLoadingMoreSearch = false }
        
        do {
            let response = try await client.searchMedia(query: querySnapshot, mediaType: mediaType, page: nextPage)
            guard lastSearchQuery == querySnapshot else { return }
            let existingIds = Set(searchResults.map(\.id))
            let newItems = response.results.filter { !existingIds.contains($0.id) }
            self.searchResults.append(contentsOf: newItems)
            self.searchPage = nextPage
        } catch {
            print("Arama sayfalama hatası: \(error.localizedDescription)")
        }
    }
    
    private func updateSections(_ sections: [MediaSection], for mediaType: MediaType) {
        if mediaType == .movie {
            self.movieSections = sections
        } else {
            self.tvSections = sections
        }
    }
}

// MARK: - Detay Ekranı ViewModel
@MainActor
final class MediaDetailViewModel: ObservableObject {
    @Published private(set) var history: [MediaItem]
    @Published private(set) var detail: MediaDetailResponse?
    @Published private(set) var fallbackOverview: String?
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var trailerKey: String?
    @Published private(set) var isLoadingTrailer = false
    @Published var isPlayingTrailer = false
    @Published private(set) var trailerNotFound = false
    
    private let initialItem: MediaItem
    private let client: any TMDBClientProtocol
    
    init(initialItem: MediaItem, client: any TMDBClientProtocol) {
        self.initialItem = initialItem
        self.history = [initialItem]
        self.client = client
    }
    
    var currentItem: MediaItem {
        history.last ?? initialItem
    }
    
    var canGoBack: Bool {
        history.count > 1
    }
    
    var displayOverview: String {
        if let detailOverview = detail?.overview,
           !detailOverview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return detailOverview
        }
        if !currentItem.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return currentItem.overview
        }
        if let fallbackOverview, !fallbackOverview.isEmpty {
            return fallbackOverview
        }
        return "Bu yapım için özet bilgisi bulunamadı."
    }
    
    var similarItems: [MediaItem] {
        guard let raw = detail?.similar?.results else { return [] }
        return raw.prefix(12).map { item in
            var copy = item
            copy.mediaType = currentItem.mediaType
            return copy
        }
    }
    
    func navigate(to item: MediaItem) {
        history.append(item)
        resetState()
    }
    
    func goBack() {
        guard history.count > 1 else { return }
        _ = history.popLast()
        resetState()
    }
    
    func loadCurrentItem(autoPlayTrailerIfFirst: Bool) async {
        let targetItem = currentItem
        isLoadingDetails = true
        
        do {
            let result = try await client.fetchDetails(for: targetItem)
            guard !Task.isCancelled, currentItem.id == targetItem.id else { return }
            self.detail = result.detail
            self.fallbackOverview = result.fallbackOverview
        } catch is CancellationError {
            return
        } catch {
            print("Detay yükleme hatası: \(error.localizedDescription)")
        }
        
        if currentItem.id == targetItem.id {
            isLoadingDetails = false
            if autoPlayTrailerIfFirst && history.count == 1 {
                await loadAndPlayTrailer()
            }
        }
    }
    
    func loadAndPlayTrailer() async {
        guard !isLoadingTrailer else { return }
        if trailerKey != nil {
            isPlayingTrailer = true
            return
        }
        
        let targetItem = currentItem
        isLoadingTrailer = true
        trailerNotFound = false
        
        defer {
            if currentItem.id == targetItem.id {
                isLoadingTrailer = false
            }
        }
        
        do {
            let key = try await client.fetchTrailerKey(for: targetItem)
            guard !Task.isCancelled, currentItem.id == targetItem.id else { return }
            if let key {
                self.trailerKey = key
                self.isPlayingTrailer = true
            } else {
                self.trailerNotFound = true
            }
        } catch {
            if currentItem.id == targetItem.id {
                self.trailerNotFound = true
            }
        }
    }
    
    private func resetState() {
        detail = nil
        fallbackOverview = nil
        trailerKey = nil
        isPlayingTrailer = false
        trailerNotFound = false
        isLoadingTrailer = false
    }
}

// MARK: - NSCache Tabanlı Görsel Önbellek Bileşeni
nonisolated final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    
    private let cache: NSCache<NSURL, PlatformImage> = {
        let c = NSCache<NSURL, PlatformImage>()
        c.countLimit = 250
        c.totalCostLimit = 80 * 1024 * 1024 // ~80 MB
        return c
    }()
    
    private init() {}
    
    func image(for url: URL) -> PlatformImage? {
        cache.object(forKey: url as NSURL)
    }
    
    func insert(_ image: PlatformImage, for url: URL, cost: Int) {
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }
}

struct CachedAsyncImage<Placeholder: View, Failure: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: () -> Placeholder
    @ViewBuilder let failure: () -> Failure
    
    @State private var loadedImage: PlatformImage?
    @State private var loadedURL: URL?
    @State private var didFail = false
    
    private var displayImage: PlatformImage? {
        guard let url else { return nil }
        if let cached = ImageCache.shared.image(for: url) {
            return cached
        }
        return loadedURL == url ? loadedImage : nil
    }
    
    var body: some View {
        Group {
            if let image = displayImage {
                platformSwiftUIImage(image)
                    .resizable()
                    .scaledToFill()
            } else if url == nil || didFail {
                failure()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            await loadImage()
        }
    }
    
    private func platformSwiftUIImage(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }
    
    private func loadImage() async {
        guard let url else {
            didFail = true
            return
        }
        
        if let cached = ImageCache.shared.image(for: url) {
            loadedImage = cached
            loadedURL = url
            didFail = false
            return
        }
        
        didFail = false
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard !Task.isCancelled else { return }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                didFail = true
                return
            }
            if let decoded = PlatformImage(data: data) {
                ImageCache.shared.insert(decoded, for: url, cost: data.count)
                loadedImage = decoded
                loadedURL = url
            } else {
                didFail = true
            }
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            didFail = true
        }
    }
}

// MARK: - YouTube Fragman Oynatıcı (iOS / iPadOS / macOS Uyumlu)
#if canImport(UIKit)
struct YouTubePlayerView: UIViewRepresentable {
    let videoKey: String
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.backgroundColor = .black
        webView.isOpaque = false
        return webView
    }
    
    func updateUIView(_ uiView: WKWebView, context: Context) {
        guard let url = URL(string: "https://www.youtube.com/embed/\(videoKey)?playsinline=1&autoplay=1&rel=0") else { return }
        if uiView.url != url {
            var request = URLRequest(url: url)
            request.setValue("https://www.themoviedb.org", forHTTPHeaderField: "Referer")
            uiView.load(request)
        }
    }
}
#elseif canImport(AppKit)
struct YouTubePlayerView: NSViewRepresentable {
    let videoKey: String
    
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        return WKWebView(frame: .zero, configuration: config)
    }
    
    func updateNSView(_ nsView: WKWebView, context: Context) {
        guard let url = URL(string: "https://www.youtube.com/embed/\(videoKey)?playsinline=1&autoplay=1&rel=0") else { return }
        if nsView.url != url {
            var request = URLRequest(url: url)
            request.setValue("https://www.themoviedb.org", forHTTPHeaderField: "Referer")
            nsView.load(request)
        }
    }
}
#endif

// MARK: - Ekran Ölçüleri, Tema, Efektler ve Logo
struct LayoutMetrics {
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let featuredHeight: CGFloat
    let cardSpacing: CGFloat
    let horizontalPadding: CGFloat
    let isWideScreen: Bool
    
    init(width: CGFloat) {
        if width >= 1000 {
            self.cardWidth = 200
            self.cardHeight = 300
            self.featuredHeight = 400
            self.cardSpacing = 20
            self.horizontalPadding = 24
            self.isWideScreen = true
        } else if width >= 700 {
            self.cardWidth = 170
            self.cardHeight = 255
            self.featuredHeight = 310
            self.cardSpacing = 16
            self.horizontalPadding = 20
            self.isWideScreen = true
        } else {
            let dynamicCardW = max(122, min(146, (width - 44) / 2.55))
            self.cardWidth = dynamicCardW
            self.cardHeight = dynamicCardW * 1.5
            self.featuredHeight = max(205, min(245, width * 0.58))
            self.cardSpacing = 12
            self.horizontalPadding = 16
            self.isWideScreen = false
        }
    }
}

struct EsflixTheme {
    static let background = Color(red: 0.06, green: 0.05, blue: 0.13)
    static let cardBackground = Color(red: 0.13, green: 0.11, blue: 0.23).opacity(0.82)
    
    static let rosePink = Color(red: 0.98, green: 0.28, blue: 0.64)
    static let orchid = Color(red: 0.78, green: 0.26, blue: 0.86)
    static let softPurple = Color(red: 0.54, green: 0.24, blue: 0.90)
    static let deepViolet = Color(red: 0.24, green: 0.15, blue: 0.46)
    static let softLavender = Color(red: 0.88, green: 0.72, blue: 1.0)
    
    static let gradient = LinearGradient(
        colors: [rosePink, orchid, softPurple],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let softHeroGradient = LinearGradient(
        colors: [
            rosePink.opacity(0.75),
            orchid.opacity(0.65),
            softPurple.opacity(0.55),
            deepViolet.opacity(0.85)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let windGradient = LinearGradient(
        colors: [.clear, softPurple.opacity(0.55), orchid.opacity(0.85), rosePink],
        startPoint: .leading,
        endPoint: .trailing
    )
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

struct SkeletonPulseModifier: ViewModifier {
    @State private var isDimmed = false
    
    func body(content: Content) -> some View {
        content
            .opacity(isDimmed ? 0.4 : 0.85)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: isDimmed)
            .onAppear { isDimmed = true }
    }
}

struct WindStreaks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.height * 0.24))
        path.addQuadCurve(
            to: CGPoint(x: rect.width * 0.95, y: rect.height * 0.20),
            control: CGPoint(x: rect.width * 0.48, y: rect.height * 0.04)
        )
        path.move(to: CGPoint(x: rect.width * 0.08, y: rect.height * 0.52))
        path.addQuadCurve(
            to: CGPoint(x: rect.width, y: rect.height * 0.49),
            control: CGPoint(x: rect.width * 0.55, y: rect.height * 0.38)
        )
        path.move(to: CGPoint(x: rect.width * 0.22, y: rect.height * 0.80))
        path.addQuadCurve(
            to: CGPoint(x: rect.width * 0.90, y: rect.height * 0.78),
            control: CGPoint(x: rect.width * 0.55, y: rect.height * 0.95)
        )
        return path
    }
}

struct EsflixLogoView: View {
    var body: some View {
        HStack(spacing: -6) {
            ZStack(alignment: .trailing) {
                WindStreaks()
                    .stroke(
                        EsflixTheme.windGradient,
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                    )
                    .frame(width: 36, height: 24)
                    .offset(x: -7, y: 1)
                    .blur(radius: 0.3)
                    .shadow(color: EsflixTheme.orchid.opacity(0.6), radius: 8)
                
                Text("E")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .italic()
                    .foregroundStyle(EsflixTheme.gradient)
                    .shadow(color: EsflixTheme.rosePink.opacity(0.5), radius: 10, x: 0, y: 2)
            }
            
            Text("SFLIX")
                .font(.system(size: 23, weight: .black, design: .rounded))
                .italic()
                .tracking(1.3)
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, EsflixTheme.softLavender],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(.leading, 6)
        }
        .padding(.leading, 4)
    }
}

// MARK: - Taşmasız Film / Dizi Kartı
struct MediaCardView: View {
    let item: MediaItem
    let width: CGFloat
    let height: CGFloat
    let isFavorite: Bool
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void
    
    @State private var isHovered = false
    
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 7) {
                    Color.clear
                        .frame(width: width, height: height)
                        .overlay {
                            CachedAsyncImage(url: item.posterURL) {
                                EsflixTheme.softHeroGradient
                                    .overlay(ProgressView().tint(.white))
                            } failure: {
                                EsflixTheme.softHeroGradient
                                    .overlay(
                                        Image(systemName: item.mediaType == .tv ? "tv" : "film.fill")
                                            .font(.title2)
                                            .foregroundStyle(.white.opacity(0.4))
                                    )
                            }
                        }
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(
                                    isHovered ? EsflixTheme.rosePink.opacity(0.75) : Color.white.opacity(0.08),
                                    lineWidth: isHovered ? 2 : 1
                                )
                        )
                    
                    Text(item.title)
                        .font(width >= 180 ? .callout.bold() : .subheadline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(EsflixTheme.softLavender)
                        Text(item.ratingText)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                        Text("• \(item.yearText)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(width: width)
            }
            .buttonStyle(PressableButtonStyle())
            
            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.caption.bold())
                    .foregroundStyle(isFavorite ? EsflixTheme.rosePink : .white)
                    .padding(7)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .padding(7)
        }
        .scaleEffect(isHovered ? 1.04 : 1.0)
        .shadow(color: isHovered ? EsflixTheme.rosePink.opacity(0.45) : .clear, radius: 14, y: 6)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Ana Ekran
struct ContentView: View {
    @StateObject private var discoverVM: DiscoverViewModel
    @StateObject private var favoritesStore: FavoritesStore
    @StateObject private var networkMonitor = NetworkMonitor()
    
    private let client: any TMDBClientProtocol
    
    @State private var selectedTab = 0
    @State private var selectedMediaType: MediaType = .movie
    @State private var selectedCategoryId = 0
    @State private var selectedListSegment = 0
    @State private var isSearching = false
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    
    @State private var selectedItem: MediaItem?
    @State private var autoPlayTrailer = false
    @State private var activeSeeAllSectionId: String?
    
    @Namespace private var categoryNamespace
    
    init(client: any TMDBClientProtocol = TMDBClient()) {
        self.client = client
        _discoverVM = StateObject(wrappedValue: DiscoverViewModel(client: client))
        _favoritesStore = StateObject(wrappedValue: FavoritesStore())
    }
    
    var currentSections: [MediaSection] {
        discoverVM.sections(for: selectedMediaType)
    }
    
    var currentCategories: [MediaCategory] {
        discoverVM.categories(for: selectedMediaType)
    }
    
    var activeFeaturedItem: MediaItem? {
        if let selectedSection = currentSections.first(where: { $0.category.id == selectedCategoryId }),
           let first = selectedSection.items.first {
            return first
        }
        return currentSections.first?.items.first
    }
    
    var selectedCategoryName: String {
        currentCategories.first(where: { $0.id == selectedCategoryId })?.name ?? "Tümü"
    }
    
    var orderedSections: [MediaSection] {
        guard selectedCategoryId != 0 else { return currentSections }
        let selected = currentSections.filter { $0.category.id == selectedCategoryId }
        let others = currentSections.filter { $0.category.id != selectedCategoryId }
        return selected + others
    }
    
    var body: some View {
        TabView(selection: $selectedTab) {
            discoverView
                .tabItem {
                    Label("Keşfet", systemImage: "sparkles")
                }
                .tag(0)
            
            myListsView
                .tabItem {
                    Label("Listem", systemImage: "heart.fill")
                }
                .tag(1)
        }
        .tint(EsflixTheme.rosePink)
        .preferredColorScheme(.dark)
        .task(id: selectedMediaType) {
            await discoverVM.loadSections(for: selectedMediaType)
        }
        .task(id: "\(selectedMediaType.rawValue)_\(searchText)") {
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                discoverVM.clearSearch()
                return
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await discoverVM.searchMedia(query: trimmed, mediaType: selectedMediaType)
        }
        .sheet(item: $selectedItem, onDismiss: {
            autoPlayTrailer = false
        }) { item in
            MediaDetailSheet(
                initialItem: item,
                client: client,
                favoritesStore: favoritesStore,
                startPlayingTrailer: autoPlayTrailer
            )
        }
        .sheet(isPresented: Binding(
            get: { activeSeeAllSectionId != nil },
            set: { if !$0 { activeSeeAllSectionId = nil } }
        )) {
            if let sectionId = activeSeeAllSectionId {
                CategoryGridSheet(
                    sectionId: sectionId,
                    mediaType: selectedMediaType,
                    discoverVM: discoverVM,
                    client: client,
                    favoritesStore: favoritesStore
                )
            }
        }
    }
    
    // MARK: - Çevrimdışı Uyarı Şeridi
    @ViewBuilder
    var offlineBanner: some View {
        if !networkMonitor.isConnected {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                    .font(.caption.bold())
                Text("Çevrimdışı moddasın — Listem sekmesini kullanabilirsin")
                    .font(.caption.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(EsflixTheme.deepViolet.opacity(0.95))
            .overlay(
                Rectangle()
                    .frame(height: 1)
                    .foregroundStyle(EsflixTheme.rosePink.opacity(0.45)),
                alignment: .bottom
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    
    // MARK: - Keşfet Görünümü
    var discoverView: some View {
        GeometryReader { geo in
            let metrics = LayoutMetrics(width: geo.size.width)
            
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    offlineBanner
                    
                    // SABİT ÜST ŞERİT
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                    selectedTab = 0
                                    selectedCategoryId = 0
                                    isSearching = false
                                    searchText = ""
                                    isSearchFocused = false
                                    discoverVM.clearSearch()
                                    proxy.scrollTo("topAnchor", anchor: .top)
                                }
                            } label: {
                                EsflixLogoView()
                            }
                            .buttonStyle(PressableButtonStyle())
                            
                            Spacer()
                            
                            HStack(spacing: 2) {
                                mediaTypePill(.movie)
                                mediaTypePill(.tv)
                            }
                            .padding(3)
                            .background(EsflixTheme.cardBackground)
                            .clipShape(Capsule())
                            
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    isSearching.toggle()
                                    if isSearching {
                                        isSearchFocused = true
                                    } else {
                                        searchText = ""
                                        isSearchFocused = false
                                        discoverVM.clearSearch()
                                    }
                                }
                            } label: {
                                Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                                    .font(.headline)
                                    .foregroundStyle(.white.opacity(0.95))
                                    .frame(width: 38, height: 38)
                                    .background(
                                        isSearching
                                        ? AnyShapeStyle(EsflixTheme.gradient)
                                        : AnyShapeStyle(EsflixTheme.cardBackground)
                                    )
                                    .clipShape(Circle())
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                        .padding(.horizontal, metrics.horizontalPadding)
                        .padding(.top, 8)
                        
                        // Aktif Arama Çubuğu
                        if isSearching {
                            HStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(EsflixTheme.softLavender)
                                
                                TextField(
                                    selectedMediaType == .movie
                                    ? "Film adı yazın (örn. Interstellar, Batman)..."
                                    : "Dizi adı yazın (örn. Breaking Bad, Dark)...",
                                    text: $searchText
                                )
                                .foregroundStyle(.white)
                                .tint(EsflixTheme.rosePink)
                                .focused($isSearchFocused)
                                .submitLabel(.search)
                                
                                if discoverVM.isSearchingAPI {
                                    ProgressView()
                                        .tint(EsflixTheme.rosePink)
                                } else if !searchText.isEmpty {
                                    Button {
                                        searchText = ""
                                        discoverVM.clearSearch()
                                        isSearchFocused = true
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                    .buttonStyle(PressableButtonStyle())
                                }
                            }
                            .padding(12)
                            .background(EsflixTheme.cardBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(EsflixTheme.rosePink.opacity(0.45), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal, metrics.horizontalPadding)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        
                        // Sabit Kategori Seçici
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ScrollViewReader { categoryProxy in
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 9) {
                                        ForEach(currentCategories) { category in
                                            let isSelected = (selectedCategoryId == category.id)
                                            
                                            Button {
                                                withAnimation(.spring(response: 0.36, dampingFraction: 0.74)) {
                                                    selectedCategoryId = category.id
                                                    categoryProxy.scrollTo(category.id, anchor: .center)
                                                    proxy.scrollTo("topAnchor", anchor: .top)
                                                }
                                            } label: {
                                                HStack(spacing: 6) {
                                                    if isSelected {
                                                        Circle()
                                                            .fill(Color.white)
                                                            .frame(width: 6, height: 6)
                                                            .transition(.scale.combined(with: .opacity))
                                                    }
                                                    
                                                    Text(category.name)
                                                        .font(.subheadline.bold())
                                                        .foregroundStyle(isSelected ? .white : .white.opacity(0.75))
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 8)
                                                .background {
                                                    if isSelected {
                                                        Capsule()
                                                            .fill(EsflixTheme.gradient)
                                                            .matchedGeometryEffect(id: "activeCategoryPill", in: categoryNamespace)
                                                            .overlay(
                                                                Capsule()
                                                                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
                                                            )
                                                            .shadow(color: EsflixTheme.rosePink.opacity(0.6), radius: 8, y: 2)
                                                    } else {
                                                        Capsule()
                                                            .fill(EsflixTheme.cardBackground)
                                                            .overlay(
                                                                Capsule()
                                                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                                            )
                                                    }
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .id(category.id)
                                        }
                                    }
                                    .padding(.horizontal, metrics.horizontalPadding)
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                    .background(EsflixTheme.background.opacity(0.88))
                    
                    // KAYDIRILABİLİR İÇERİK ALANI
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 24) {
                            Color.clear
                                .frame(height: 1)
                                .id("topAnchor")
                            
                            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                searchResultsGrid(metrics: metrics)
                            } else {
                                if let featured = activeFeaturedItem {
                                    featuredCard(item: featured, metrics: metrics)
                                        .id("\(selectedMediaType.rawValue)_\(selectedCategoryId)_\(featured.id)")
                                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                                        .animation(.easeInOut(duration: 0.35), value: selectedCategoryId)
                                        .padding(.horizontal, metrics.horizontalPadding)
                                }
                                
                                if discoverVM.isLoading && currentSections.isEmpty {
                                    skeletonLoadingView(metrics: metrics)
                                } else if let error = discoverVM.errorMessage, currentSections.isEmpty {
                                    errorBannerCard(message: error) {
                                        Task { await discoverVM.loadSections(for: selectedMediaType, forceReload: true) }
                                    }
                                    .padding(.horizontal, metrics.horizontalPadding)
                                } else {
                                    ForEach(orderedSections) { section in
                                        VStack(alignment: .leading, spacing: 10) {
                                            HStack {
                                                Text(section.category.sectionTitle)
                                                    .font(metrics.isWideScreen ? .title2.bold() : .title3.bold())
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                
                                                Spacer()
                                                
                                                Button {
                                                    activeSeeAllSectionId = section.id
                                                } label: {
                                                    HStack(spacing: 4) {
                                                        Text("Tümünü Gör")
                                                            .font(.caption.bold())
                                                        Image(systemName: "chevron.right")
                                                            .font(.caption2.bold())
                                                    }
                                                    .foregroundStyle(EsflixTheme.softLavender)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(EsflixTheme.cardBackground)
                                                    .clipShape(Capsule())
                                                }
                                                .buttonStyle(PressableButtonStyle())
                                            }
                                            .padding(.horizontal, metrics.horizontalPadding)
                                            
                                            ScrollView(.horizontal, showsIndicators: false) {
                                                LazyHStack(spacing: metrics.cardSpacing) {
                                                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                                        MediaCardView(
                                                            item: item,
                                                            width: metrics.cardWidth,
                                                            height: metrics.cardHeight,
                                                            isFavorite: favoritesStore.isFavorite(item),
                                                            onSelect: {
                                                                autoPlayTrailer = false
                                                                selectedItem = item
                                                            },
                                                            onToggleFavorite: {
                                                                withAnimation(.spring()) {
                                                                    favoritesStore.toggleFavorite(item)
                                                                }
                                                            }
                                                        )
                                                        .onAppear {
                                                            if index >= section.items.count - 6 {
                                                                Task {
                                                                    await discoverVM.loadMore(for: section.id, mediaType: selectedMediaType)
                                                                }
                                                            }
                                                        }
                                                    }
                                                    
                                                    if section.isLoadingMore {
                                                        ProgressView()
                                                            .tint(EsflixTheme.rosePink)
                                                            .frame(width: 60, height: metrics.cardHeight)
                                                    }
                                                }
                                                .padding(.horizontal, metrics.horizontalPadding)
                                                .padding(.vertical, 8)
                                            }
                                        }
                                        .id("section_\(section.id)")
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 36)
                    }
                    .refreshable {
                        await discoverVM.loadSections(for: selectedMediaType, forceReload: true)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .background {
                ZStack {
                    EsflixTheme.background
                    
                    Circle()
                        .fill(EsflixTheme.rosePink.opacity(0.18))
                        .frame(width: 320, height: 320)
                        .blur(radius: 90)
                        .offset(x: -geo.size.width * 0.28, y: -geo.size.height * 0.32)
                    
                    Circle()
                        .fill(EsflixTheme.softPurple.opacity(0.22))
                        .frame(width: 340, height: 340)
                        .blur(radius: 100)
                        .offset(x: geo.size.width * 0.3, y: 80)
                }
                .ignoresSafeArea()
            }
        }
    }
    
    func errorBannerCard(message: String, onRetry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            
            Button(action: onRetry) {
                Text("Tekrar Dene")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(EsflixTheme.gradient)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EsflixTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
    
    func mediaTypePill(_ type: MediaType) -> some View {
        let isSelected = selectedMediaType == type
        return Button {
            guard selectedMediaType != type else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                selectedMediaType = type
                selectedCategoryId = 0
            }
        } label: {
            Text(type.displayName)
                .font(.caption.bold())
                .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    isSelected
                    ? AnyShapeStyle(EsflixTheme.gradient)
                    : AnyShapeStyle(Color.clear)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    
    func skeletonLoadingView(metrics: LayoutMetrics) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            RoundedRectangle(cornerRadius: 24)
                .fill(EsflixTheme.cardBackground)
                .frame(height: metrics.featuredHeight)
                .padding(.horizontal, metrics.horizontalPadding)
                .modifier(SkeletonPulseModifier())
            
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(EsflixTheme.cardBackground)
                        .frame(width: 180, height: 22)
                        .padding(.horizontal, metrics.horizontalPadding)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: metrics.cardSpacing) {
                            ForEach(0..<5, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(EsflixTheme.cardBackground)
                                    .frame(width: metrics.cardWidth, height: metrics.cardHeight)
                            }
                        }
                        .padding(.horizontal, metrics.horizontalPadding)
                    }
                }
                .modifier(SkeletonPulseModifier())
            }
        }
    }
    
    func searchResultsGrid(metrics: LayoutMetrics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Arama Sonuçları (\(discoverVM.searchResults.count))")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, metrics.horizontalPadding)
            
            if let searchError = discoverVM.searchError {
                errorBannerCard(message: searchError) {
                    Task { await discoverVM.searchMedia(query: searchText, mediaType: selectedMediaType) }
                }
                .padding(.horizontal, metrics.horizontalPadding)
            } else if discoverVM.searchResults.isEmpty && !discoverVM.isSearchingAPI {
                Text("\"\(searchText)\" için sonuç bulunamadı.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, metrics.horizontalPadding)
            } else {
                let columns = [GridItem(.adaptive(minimum: metrics.cardWidth), spacing: metrics.cardSpacing)]
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(Array(discoverVM.searchResults.enumerated()), id: \.element.id) { index, item in
                        MediaCardView(
                            item: item,
                            width: metrics.cardWidth,
                            height: metrics.cardHeight,
                            isFavorite: favoritesStore.isFavorite(item),
                            onSelect: {
                                autoPlayTrailer = false
                                selectedItem = item
                            },
                            onToggleFavorite: {
                                withAnimation(.spring()) {
                                    favoritesStore.toggleFavorite(item)
                                }
                            }
                        )
                        .onAppear {
                            if index >= discoverVM.searchResults.count - 4 {
                                Task {
                                    await discoverVM.loadMoreSearch(mediaType: selectedMediaType)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, metrics.horizontalPadding)
                
                if discoverVM.isLoadingMoreSearch {
                    ProgressView()
                        .tint(EsflixTheme.rosePink)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
        }
    }
    
    // MARK: - Listem (Favorilerim & İzleme Listem)
    var myListsView: some View {
        GeometryReader { geo in
            let horizontalPadding: CGFloat = geo.size.width >= 700 ? 24 : 16
            
            VStack(alignment: .leading, spacing: 16) {
                offlineBanner
                
                HStack {
                    Button {
                        withAnimation(.spring()) {
                            selectedTab = 0
                            selectedCategoryId = 0
                            isSearching = false
                            searchText = ""
                            discoverVM.clearSearch()
                        }
                    } label: {
                        EsflixLogoView()
                    }
                    .buttonStyle(PressableButtonStyle())
                    
                    Spacer()
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.top, 8)
                
                HStack(spacing: 10) {
                    listSegmentButton(title: "Favorilerim (\(favoritesStore.favorites.count))", icon: "heart.fill", index: 0)
                    listSegmentButton(title: "İzleme Listem (\(favoritesStore.watchlist.count))", icon: "bookmark.fill", index: 1)
                }
                .padding(.horizontal, horizontalPadding)
                
                let activeList = selectedListSegment == 0
                    ? favoritesStore.sortedFavorites
                    : favoritesStore.sortedWatchlist
                
                if activeList.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: selectedListSegment == 0 ? "heart.slash" : "bookmark.slash")
                            .font(.system(size: 48))
                            .foregroundStyle(EsflixTheme.gradient)
                        Text(selectedListSegment == 0 ? "Henüz favorin yok" : "İzleme listen henüz boş")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text(
                            selectedListSegment == 0
                            ? "Film veya dizilerin üzerindeki kalp butonuna dokunarak listeni oluşturabilirsin."
                            : "Daha sonra izlemek istediğin yapımları yer imi butonuyla buraya kaydedebilirsin."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(activeList) { item in
                                ZStack(alignment: .trailing) {
                                    Button {
                                        autoPlayTrailer = false
                                        selectedItem = item
                                    } label: {
                                        HStack(spacing: 14) {
                                            Color.clear
                                                .frame(width: 72, height: 108)
                                                .overlay {
                                                    CachedAsyncImage(url: item.posterURL) {
                                                        EsflixTheme.softHeroGradient
                                                    } failure: {
                                                        EsflixTheme.gradient
                                                            .overlay(Image(systemName: "film").foregroundStyle(.white.opacity(0.7)))
                                                    }
                                                }
                                                .clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                            
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(item.title)
                                                    .font(.headline)
                                                    .foregroundStyle(.white)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                Text("\(item.mediaType == .tv ? "Dizi" : "Film") • \(item.primaryGenreName) • \(item.yearText)")
                                                    .font(.subheadline)
                                                    .foregroundStyle(.white.opacity(0.6))
                                                    .lineLimit(1)
                                                Label(item.ratingText, systemImage: "star.fill")
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(EsflixTheme.softLavender)
                                            }
                                            
                                            Spacer()
                                        }
                                        .padding(14)
                                        .padding(.trailing, 42)
                                        .background(EsflixTheme.cardBackground)
                                        .clipShape(RoundedRectangle(cornerRadius: 18))
                                    }
                                    .buttonStyle(PressableButtonStyle())
                                    
                                    Button {
                                        withAnimation(.spring()) {
                                            if selectedListSegment == 0 {
                                                favoritesStore.toggleFavorite(item)
                                            } else {
                                                favoritesStore.toggleWatchlist(item)
                                            }
                                        }
                                    } label: {
                                        Image(systemName: selectedListSegment == 0 ? "heart.fill" : "bookmark.fill")
                                            .foregroundStyle(selectedListSegment == 0 ? EsflixTheme.rosePink : EsflixTheme.softLavender)
                                            .font(.title3)
                                            .padding(14)
                                    }
                                    .buttonStyle(PressableButtonStyle())
                                    .padding(.trailing, 4)
                                }
                            }
                        }
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, 24)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(EsflixTheme.background.ignoresSafeArea())
        }
    }
    
    func listSegmentButton(title: String, icon: String, index: Int) -> some View {
        let isSelected = selectedListSegment == index
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                selectedListSegment = index
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isSelected ? .white : .white.opacity(0.7))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .padding(.horizontal, 8)
                .background(
                    isSelected
                    ? AnyShapeStyle(EsflixTheme.gradient)
                    : AnyShapeStyle(EsflixTheme.cardBackground)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableButtonStyle())
    }
    
    // MARK: - Öne Çıkan Afiş Bileşeni
    func featuredCard(item: MediaItem, metrics: LayoutMetrics) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(height: metrics.featuredHeight)
                .overlay {
                    CachedAsyncImage(url: item.backdropURL ?? item.posterURL) {
                        EsflixTheme.softHeroGradient
                    } failure: {
                        EsflixTheme.softHeroGradient
                    }
                }
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [
                            EsflixTheme.rosePink.opacity(0.18),
                            EsflixTheme.softPurple.opacity(0.28),
                            EsflixTheme.background.opacity(0.94)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 24))
            
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(selectedCategoryId == 0 ? "ÖNE ÇIKAN" : "ÖNE ÇIKAN • \(selectedCategoryName.uppercased())")
                        .font(.caption2.bold())
                        .tracking(1.2)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                    
                    Label(item.ratingText, systemImage: "star.fill")
                        .font(.caption.bold())
                        .foregroundStyle(EsflixTheme.softLavender)
                }
                
                Text(item.title)
                    .font(metrics.isWideScreen ? .largeTitle.bold() : .title3.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                
                if metrics.isWideScreen && !item.overview.isEmpty {
                    Text(item.overview)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(2)
                        .frame(maxWidth: 620, alignment: .leading)
                }
                
                HStack(spacing: 8) {
                    Button {
                        autoPlayTrailer = true
                        selectedItem = item
                    } label: {
                        Label("Fragmanı İzle", systemImage: "play.fill")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(EsflixTheme.gradient)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())
                    
                    Button {
                        autoPlayTrailer = false
                        selectedItem = item
                    } label: {
                        Text("Detay")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())
                    
                    Button {
                        withAnimation(.spring()) {
                            favoritesStore.toggleFavorite(item)
                        }
                    } label: {
                        Image(systemName: favoritesStore.isFavorite(item) ? "heart.fill" : "heart")
                            .font(.subheadline.bold())
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial)
                            .foregroundStyle(favoritesStore.isFavorite(item) ? EsflixTheme.rosePink : .white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    
                    Button {
                        withAnimation(.spring()) {
                            favoritesStore.toggleWatchlist(item)
                        }
                    } label: {
                        Image(systemName: favoritesStore.isInWatchlist(item) ? "bookmark.fill" : "bookmark")
                            .font(.subheadline.bold())
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial)
                            .foregroundStyle(favoritesStore.isInWatchlist(item) ? EsflixTheme.softLavender : .white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(metrics.isWideScreen ? 28 : 16)
        }
        .shadow(color: EsflixTheme.orchid.opacity(0.28), radius: 20, y: 8)
    }
}

// MARK: - "Tümünü Gör" Sonsuz Kaydırmalı Izgara Ekranı
struct CategoryGridSheet: View {
    let sectionId: String
    let mediaType: MediaType
    @ObservedObject var discoverVM: DiscoverViewModel
    let client: any TMDBClientProtocol
    @ObservedObject var favoritesStore: FavoritesStore
    
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItem: MediaItem?
    
    private var section: MediaSection? {
        discoverVM.sections(for: mediaType).first(where: { $0.id == sectionId })
    }
    
    var body: some View {
        GeometryReader { geo in
            let metrics = LayoutMetrics(width: geo.size.width)
            
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section?.category.sectionTitle ?? "Tümü")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        if let count = section?.items.count {
                            Text("\(count) içerik yüklendi • Kaydırdıkça devam eder")
                                .font(.caption)
                                .foregroundStyle(EsflixTheme.softLavender)
                        }
                    }
                    
                    Spacer()
                    
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 34, height: 34)
                            .background(EsflixTheme.cardBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(.horizontal, metrics.horizontalPadding)
                .padding(.vertical, 14)
                .background(EsflixTheme.background.opacity(0.95))
                
                if let section {
                    ScrollView(showsIndicators: false) {
                        let columns = [GridItem(.adaptive(minimum: metrics.cardWidth), spacing: metrics.cardSpacing)]
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                MediaCardView(
                                    item: item,
                                    width: metrics.cardWidth,
                                    height: metrics.cardHeight,
                                    isFavorite: favoritesStore.isFavorite(item),
                                    onSelect: { selectedItem = item },
                                    onToggleFavorite: {
                                        withAnimation(.spring()) {
                                            favoritesStore.toggleFavorite(item)
                                        }
                                    }
                                )
                                .onAppear {
                                    if index >= section.items.count - 6 {
                                        Task {
                                            await discoverVM.loadMore(for: section.id, mediaType: mediaType)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, metrics.horizontalPadding)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        
                        if section.isLoadingMore {
                            ProgressView()
                                .tint(EsflixTheme.rosePink)
                                .padding()
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(EsflixTheme.background.ignoresSafeArea())
        }
        .sheet(item: $selectedItem) { item in
            MediaDetailSheet(
                initialItem: item,
                client: client,
                favoritesStore: favoritesStore,
                startPlayingTrailer: false
            )
        }
    }
}

// MARK: - Film & Dizi Detay, Oyuncular, Benzer Yapımlar & Fragman Penceresi
struct MediaDetailSheet: View {
    @StateObject private var viewModel: MediaDetailViewModel
    @ObservedObject var favoritesStore: FavoritesStore
    let startPlayingTrailer: Bool
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    
    init(
        initialItem: MediaItem,
        client: any TMDBClientProtocol,
        favoritesStore: FavoritesStore,
        startPlayingTrailer: Bool
    ) {
        _viewModel = StateObject(wrappedValue: MediaDetailViewModel(initialItem: initialItem, client: client))
        self.favoritesStore = favoritesStore
        self.startPlayingTrailer = startPlayingTrailer
    }
    
    private var currentItem: MediaItem {
        viewModel.currentItem
    }
    
    var body: some View {
        GeometryReader { geo in
            let horizontalPadding: CGFloat = 16
            let contentWidth = max(geo.size.width - (horizontalPadding * 2), 200)
            let heroHeight = min(max(contentWidth * 9 / 16, 195), 340)
            
            VStack(spacing: 0) {
                HStack {
                    if viewModel.canGoBack {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                viewModel.goBack()
                            }
                        } label: {
                            Label("Önceki", systemImage: "chevron.left")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(EsflixTheme.cardBackground)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    
                    Spacer()
                    
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 34, height: 34)
                            .background(EsflixTheme.cardBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.top, 14)
                .padding(.bottom, 8)
                
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        ZStack {
                            if viewModel.isPlayingTrailer, let trailerKey = viewModel.trailerKey {
                                YouTubePlayerView(videoKey: trailerKey)
                                    .frame(width: contentWidth, height: heroHeight)
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                            } else {
                                Color.clear
                                    .frame(width: contentWidth, height: heroHeight)
                                    .overlay {
                                        CachedAsyncImage(url: currentItem.backdropURL ?? currentItem.posterURL) {
                                            EsflixTheme.softHeroGradient
                                        } failure: {
                                            EsflixTheme.softHeroGradient
                                        }
                                    }
                                    .clipped()
                                    .overlay(
                                        LinearGradient(
                                            colors: [.black.opacity(0.18), EsflixTheme.background.opacity(0.85)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                
                                Button {
                                    Task { await viewModel.loadAndPlayTrailer() }
                                } label: {
                                    VStack(spacing: 8) {
                                        if viewModel.isLoadingTrailer {
                                            ProgressView()
                                                .tint(.white)
                                                .scaleEffect(1.3)
                                        } else {
                                            Image(systemName: "play.circle.fill")
                                                .font(.system(size: 58))
                                                .foregroundStyle(.white.opacity(0.95))
                                                .shadow(color: EsflixTheme.rosePink.opacity(0.6), radius: 12)
                                        }
                                        
                                        Text(viewModel.isLoadingTrailer ? "Fragman Yükleniyor..." : "Fragmanı Oynat")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 6)
                                            .background(.ultraThinMaterial)
                                            .foregroundStyle(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                        
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(currentItem.title)
                                    .font(.title2.bold())
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                                
                                HStack(spacing: 6) {
                                    Text(currentItem.yearText)
                                    if let duration = viewModel.detail?.durationText {
                                        Text("• \(duration)")
                                    }
                                    Text("• ★ \(currentItem.ratingText)")
                                }
                                .font(.subheadline.bold())
                                .foregroundStyle(EsflixTheme.softLavender)
                            }
                            
                            Spacer(minLength: 8)
                            
                            HStack(spacing: 8) {
                                Button {
                                    withAnimation(.spring()) {
                                        favoritesStore.toggleWatchlist(currentItem)
                                    }
                                } label: {
                                    Image(systemName: favoritesStore.isInWatchlist(currentItem) ? "bookmark.fill" : "bookmark")
                                        .font(.headline)
                                        .foregroundStyle(favoritesStore.isInWatchlist(currentItem) ? EsflixTheme.softLavender : .white)
                                        .frame(width: 40, height: 40)
                                        .background(EsflixTheme.cardBackground)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(PressableButtonStyle())
                                
                                Button {
                                    withAnimation(.spring()) {
                                        favoritesStore.toggleFavorite(currentItem)
                                    }
                                } label: {
                                    Image(systemName: favoritesStore.isFavorite(currentItem) ? "heart.fill" : "heart")
                                        .font(.headline)
                                        .foregroundStyle(favoritesStore.isFavorite(currentItem) ? EsflixTheme.rosePink : .white)
                                        .frame(width: 40, height: 40)
                                        .background(EsflixTheme.cardBackground)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                        
                        if let genres = viewModel.detail?.genres, !genres.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(genres) { genre in
                                        Text(genre.name)
                                            .font(.caption.bold())
                                            .foregroundStyle(.white.opacity(0.9))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(EsflixTheme.cardBackground)
                                            .overlay(
                                                Capsule()
                                                    .stroke(EsflixTheme.orchid.opacity(0.45), lineWidth: 1)
                                            )
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                        
                        if viewModel.trailerNotFound {
                            Text("Bu yapım için TMDB üzerinde kayıtlı fragman bulunamadı.")
                                .font(.caption)
                                .foregroundStyle(EsflixTheme.rosePink)
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("Özet")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                if viewModel.isLoadingDetails && viewModel.detail == nil {
                                    ProgressView()
                                        .scaleEffect(0.75)
                                        .tint(EsflixTheme.rosePink)
                                }
                            }
                            Text(viewModel.displayOverview)
                                .font(.body)
                                .foregroundStyle(.white.opacity(0.85))
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        
                        if let cast = viewModel.detail?.credits?.cast, !cast.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Oyuncular")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
                                        ForEach(cast.prefix(12)) { member in
                                            VStack(spacing: 6) {
                                                Color.clear
                                                    .frame(width: 66, height: 66)
                                                    .overlay {
                                                        CachedAsyncImage(url: member.profileURL) {
                                                            EsflixTheme.cardBackground
                                                        } failure: {
                                                            EsflixTheme.cardBackground
                                                                .overlay(
                                                                    Image(systemName: "person.fill")
                                                                        .foregroundStyle(.white.opacity(0.45))
                                                                )
                                                        }
                                                    }
                                                    .clipped()
                                                    .clipShape(Circle())
                                                    .overlay(
                                                        Circle()
                                                            .stroke(EsflixTheme.orchid.opacity(0.45), lineWidth: 1.5)
                                                    )
                                                
                                                Text(member.name)
                                                    .font(.caption.bold())
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                
                                                if let character = member.character, !character.isEmpty {
                                                    Text(character)
                                                        .font(.caption2)
                                                        .foregroundStyle(.white.opacity(0.6))
                                                        .lineLimit(1)
                                                }
                                            }
                                            .frame(width: 80)
                                        }
                                    }
                                }
                            }
                        }
                        
                        if !viewModel.similarItems.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(currentItem.mediaType == .tv ? "Benzer Diziler" : "Benzer Filmler")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(viewModel.similarItems) { similar in
                                            MediaCardView(
                                                item: similar,
                                                width: 118,
                                                height: 177,
                                                isFavorite: favoritesStore.isFavorite(similar),
                                                onSelect: {
                                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                                        viewModel.navigate(to: similar)
                                                    }
                                                },
                                                onToggleFavorite: {
                                                    withAnimation(.spring()) {
                                                        favoritesStore.toggleFavorite(similar)
                                                    }
                                                }
                                            )
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                        }
                    }
                    .frame(width: contentWidth, alignment: .leading)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, 12)
                }
                
                HStack(spacing: 10) {
                    if let trailerKey = viewModel.trailerKey, viewModel.isPlayingTrailer {
                        Button {
                            if let ytURL = URL(string: "https://www.youtube.com/watch?v=\(trailerKey)") {
                                openURL(ytURL)
                            }
                        } label: {
                            Label("YouTube'da Aç", systemImage: "arrow.up.right.square")
                                .font(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(EsflixTheme.gradient)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(PressableButtonStyle())
                    } else {
                        Button {
                            Task { await viewModel.loadAndPlayTrailer() }
                        } label: {
                            Label(viewModel.isLoadingTrailer ? "Yükleniyor..." : "Fragmanı İzle", systemImage: "play.fill")
                                .font(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(EsflixTheme.gradient)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    
                    Button {
                        dismiss()
                    } label: {
                        Text("Kapat")
                            .font(.headline)
                            .lineLimit(1)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 14)
                            .background(EsflixTheme.cardBackground)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 12)
                .background(EsflixTheme.background.opacity(0.95))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background(EsflixTheme.background.ignoresSafeArea())
        }
        .task(id: currentItem.id) {
            await viewModel.loadCurrentItem(autoPlayTrailerIfFirst: startPlayingTrailer)
        }
    }
}

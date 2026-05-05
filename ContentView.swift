import SwiftUI
import MapKit
import CoreLocation
import Combine

// MARK: - 1. GPS Manager
class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var location: CLLocationCoordinate2D?
    
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let firstLocation = locations.first else { return }
        DispatchQueue.main.async { self.location = firstLocation.coordinate }
    }
}

// MARK: - 2. Data Models
struct UserPayload: Codable { let phone_number: String; let password: String; let full_name: String; let blood_type: String; let medical_info: String }
struct RequestPayload: Codable { let user_id: String; let category: String; let description: String; let latitude: Double; let longitude: Double }
struct FetchedRequest: Identifiable, Codable {
    let id: String; let user_id: String?; let category: String; let description: String
    let latitude: Double?; let longitude: Double?; let urgency_score: Double; let status: String
    let full_name: String?; let blood_type: String?; let medical_info: String?
}

// MARK: - 3. Network Managers
class NetworkManager {
    static func loginOrRegister(phone: String, pass: String, name: String, blood: String, medical: String, completion: @escaping (Bool, String, String, String, String) -> Void) {
        guard let url = URL(string: "http://127.0.0.1:8000/users/") else { return }
        let payload = UserPayload(phone_number: phone, password: pass, full_name: name, blood_type: blood, medical_info: medical)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(payload)
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 422 {
                    DispatchQueue.main.async { completion(false, "Format Error / Format Hatası", "", "", "") }
                    return
                } else if httpResponse.statusCode == 401 {
                    DispatchQueue.main.async { completion(false, "Wrong Password! / Yanlış Şifre!", "", "", "") }
                    return
                } else if httpResponse.statusCode == 200 {
                    if let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        let fetchedName = json["full_name"] as? String ?? name
                        let fetchedBlood = json["blood_type"] as? String ?? "Unknown"
                        let fetchedMedical = json["medical_info"] as? String ?? ""
                        DispatchQueue.main.async { completion(true, "Success", fetchedName, fetchedBlood, fetchedMedical) }
                    }
                    return
                }
            }
            DispatchQueue.main.async { completion(false, "Connection Error / Bağlantı Hatası", "", "", "") }
        }.resume()
    }
    
    static func adminLogin(pass: String, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "http://127.0.0.1:8000/admin/login") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["password": pass])
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 { DispatchQueue.main.async { completion(true) } }
            else { DispatchQueue.main.async { completion(false) } }
        }.resume()
    }
    
    static func sendRequest(userId: String, category: String, description: String, lat: Double, lon: Double) {
        guard let url = URL(string: "http://127.0.0.1:8000/requests/") else { return }
        let payload = RequestPayload(user_id: userId, category: category, description: description, latitude: lat, longitude: lon)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(payload)
        URLSession.shared.dataTask(with: request) { _, _, _ in }.resume()
    }
}

class AdminNetworkManager: ObservableObject {
    @Published var requests: [FetchedRequest] = []
    
    func fetchAllRequests() {
        guard let url = URL(string: "http://127.0.0.1:8000/requests/") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            if let data = data, let decoded = try? JSONDecoder().decode([FetchedRequest].self, from: data) {
                DispatchQueue.main.async { self.requests = decoded.reversed() }
            }
        }.resume()
    }

    func updateStatus(id: String, newStatus: String) {
        guard let url = URL(string: "http://127.0.0.1:8000/requests/\(id)/status") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["status": newStatus])
        URLSession.shared.dataTask(with: request) { _, _, _ in
            DispatchQueue.main.async { self.fetchAllRequests() }
        }.resume()
    }

    func deleteRequest(id: String) {
        guard let url = URL(string: "http://127.0.0.1:8000/requests/\(id)") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        URLSession.shared.dataTask(with: request) { _, _, _ in
            DispatchQueue.main.async { self.fetchAllRequests() }
        }.resume()
    }
}

// MARK: - YENİ: DİL YÖNETİCİSİ (Language Helper)
func t(_ en: String, _ tr: String, lang: String) -> String { return lang == "en" ? en : tr }

// MARK: - 4. Main App Flow
struct ContentView: View {
    @State private var userRole: String? = nil
    @AppStorage("isDarkMode") var isDarkMode: Bool = false
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @AppStorage("isAdminLoggedIn") var isAdminLoggedIn: Bool = false
    @AppStorage("appLang") var lang: String = "en" // Varsayılan Dil İngilizce
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            if let role = userRole {
                Group {
                    if role == "Victim" {
                        if isLoggedIn {
                            TabView {
                                NewRequestView().tabItem { Label(t("New Request", "Yeni Talep", lang: lang), systemImage: "hand.raised.fill") }
                                StatusView().tabItem { Label(t("My Status", "Durumum", lang: lang), systemImage: "bell.fill") }
                                ProfileView().tabItem { Label(t("Profile", "Profil", lang: lang), systemImage: "person.crop.circle") }
                            }
                        } else { LoginView() }
                    } else {
                        if isAdminLoggedIn { AdminDashboardView() } else { AdminLoginView() }
                    }
                }
                
                if (!isLoggedIn && role == "Victim") || (!isAdminLoggedIn && role == "Admin") {
                    Button(action: { userRole = nil }) {
                        Image(systemName: "arrow.left.circle.fill").font(.largeTitle).foregroundColor(.gray).shadow(radius: 2)
                            .padding(.top, 50).padding(.leading, 20)
                    }.zIndex(1)
                }
            } else {
                // BAŞLANGIÇ EKRANI (DİL SEÇENEKLİ)
                VStack(spacing: 30) {
                    HStack {
                        Spacer()
                        Menu {
                            Button("English 🇺🇸") { lang = "en" }
                            Button("Türkçe 🇹🇷") { lang = "tr" }
                        } label: {
                            Image(systemName: "globe").font(.system(size: 24)).foregroundColor(.blue).padding()
                        }
                    }.padding(.top, 40)
                    
                    Spacer()
                    Text(t("Disaster Relief", "Afet Yardım", lang: lang)).font(.system(size: 40, weight: .bold))
                    Text(t("Select Your Role", "Rolünüzü Seçin", lang: lang)).foregroundColor(.gray)
                    Button(t("Victim", "Afetzede", lang: lang)) { userRole = "Victim" }.buttonStyle(BorderedProminentButtonStyle()).controlSize(.large)
                    Button(t("Admin / Authority", "Yetkili / Admin", lang: lang)) { userRole = "Admin" }.buttonStyle(BorderedProminentButtonStyle()).controlSize(.large).tint(.red)
                    Spacer()
                }
            }
        }.ignoresSafeArea(.all, edges: .top).preferredColorScheme(isDarkMode ? .dark : .light)
    }
}

// MARK: - 5. Login Views
struct LoginView: View {
    @AppStorage("appLang") var lang: String = "en"
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @AppStorage("userName") var userName: String = ""
    @AppStorage("phoneNumber") var phoneNumber: String = ""
    @AppStorage("userPassword") var userPassword: String = ""
    @AppStorage("bloodType") var bloodType: String = "Unknown"
    @AppStorage("medicalInfo") var medicalInfo: String = ""
    
    @State private var tempName: String = ""
    @State private var tempPhone: String = ""
    @State private var tempPass: String = ""
    @State private var errorMessage: String = ""
    @State private var isChecking: Bool = false
    
    var body: some View {
        VStack(spacing: 25) {
            Image(systemName: "lock.shield.fill").font(.system(size: 80)).foregroundColor(.blue)
            Text(t("Secure Login", "Güvenli Giriş", lang: lang)).font(.largeTitle).bold()
            
            VStack(spacing: 15) {
                TextField(t("Full Name (New Users)", "Ad Soyad (Yeni Kullanıcı)", lang: lang), text: $tempName).padding().background(Color.gray.opacity(0.1)).cornerRadius(10)
                TextField(t("Phone Number", "Telefon Numarası", lang: lang), text: $tempPhone).keyboardType(.phonePad).padding().background(Color.gray.opacity(0.1)).cornerRadius(10)
                SecureField(t("Password", "Şifre", lang: lang), text: $tempPass).padding().background(Color.gray.opacity(0.1)).cornerRadius(10)
            }.padding(.horizontal, 30)
            
            if !errorMessage.isEmpty { Text(errorMessage).foregroundColor(.red).font(.headline) }
            
            Button(action: {
                if tempName.count > 2 && tempPhone.count > 5 && tempPass.count > 3 {
                    isChecking = true
                    NetworkManager.loginOrRegister(phone: tempPhone, pass: tempPass, name: tempName, blood: "Unknown", medical: "None") { success, msg, fetchedName, fetchedBlood, fetchedMed in
                        isChecking = false
                        if success { userName = fetchedName; phoneNumber = tempPhone; userPassword = tempPass; bloodType = fetchedBlood; medicalInfo = fetchedMed; isLoggedIn = true }
                        else { errorMessage = msg }
                    }
                } else { errorMessage = t("Please fill in all fields.", "Lütfen tüm alanları doldurun.", lang: lang) }
            }) {
                if isChecking { ProgressView().padding() }
                else { Text(t("Login / Register", "Giriş Yap / Kayıt Ol", lang: lang)).font(.headline).frame(maxWidth: .infinity).padding().background(Color.blue).foregroundColor(.white).cornerRadius(10).padding(.horizontal, 30) }
            }
        }
    }
}

struct AdminLoginView: View {
    @AppStorage("appLang") var lang: String = "en"
    @AppStorage("isAdminLoggedIn") var isAdminLoggedIn: Bool = false
    @State private var adminPass: String = ""
    @State private var errorMessage: String = ""
    @State private var isChecking: Bool = false
    
    var body: some View {
        VStack(spacing: 25) {
            Image(systemName: "shield.righthalf.filled").font(.system(size: 80)).foregroundColor(.red)
            Text(t("Authority Access", "Yetkili Girişi", lang: lang)).font(.largeTitle).bold()
            Text(t("Authorized personnel only.", "Sadece yetkili personel.", lang: lang)).foregroundColor(.gray)
            
            SecureField(t("Admin Master Password", "Admin Ana Şifresi", lang: lang), text: $adminPass).padding().background(Color.gray.opacity(0.1)).cornerRadius(10).padding(.horizontal, 40)
            if !errorMessage.isEmpty { Text(errorMessage).foregroundColor(.red).font(.headline) }
            
            Button(action: {
                if adminPass.count > 0 {
                    isChecking = true
                    NetworkManager.adminLogin(pass: adminPass) { success in
                        isChecking = false
                        if success { isAdminLoggedIn = true } else { errorMessage = t("Access Denied", "Erişim Reddedildi", lang: lang) }
                    }
                }
            }) {
                if isChecking { ProgressView().padding() }
                else { Text(t("Verify Identity", "Kimliği Doğrula", lang: lang)).font(.headline).frame(maxWidth: .infinity).padding().background(Color.red).foregroundColor(.white).cornerRadius(10).padding(.horizontal, 40) }
            }
        }
    }
}

// MARK: - 6. Victim Views
struct NewRequestView: View {
    @AppStorage("appLang") var lang: String = "en"
    @StateObject var locationManager = LocationManager()
    @AppStorage("phoneNumber") var phoneNumber: String = ""
    @State private var selectedCategory = "Housing"
    @State private var requestDescription = ""
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(t("Request Details", "Talep Detayları", lang: lang))) {
                    Picker(t("Category", "Kategori", lang: lang), selection: $selectedCategory) {
                        ForEach(["Housing", "Food", "Health", "Medicine", "Transport", "Other"], id: \.self) {
                            Text(t($0, translatedCategory($0), lang: lang))
                        }
                    }
                    TextField(t("What do you need?", "Neye ihtiyacınız var?", lang: lang), text: $requestDescription, axis: .vertical).lineLimit(3...6)
                }
                Section {
                    Button(action: {
                        NetworkManager.sendRequest(userId: phoneNumber, category: selectedCategory, description: requestDescription, lat: locationManager.location?.latitude ?? 0.0, lon: locationManager.location?.longitude ?? 0.0)
                        requestDescription = ""
                    }) { Text(t("Submit Request", "Talebi Gönder", lang: lang)).bold().frame(maxWidth: .infinity).foregroundColor(.white) }
                    .listRowBackground(requestDescription.isEmpty ? Color.gray : Color.blue)
                    .disabled(requestDescription.isEmpty)
                }
            }.navigationTitle(t("New Request", "Yeni Talep", lang: lang))
        }
    }
    func translatedCategory(_ cat: String) -> String {
        let dict = ["Housing": "Barınma", "Food": "Erzak", "Health": "Sağlık", "Medicine": "İlaç", "Transport": "Ulaşım", "Other": "Diğer"]
        return dict[cat] ?? cat
    }
}

struct TrackingMarker: Identifiable { let id = UUID(); let coordinate: CLLocationCoordinate2D; let isTruck: Bool }

struct StatusView: View {
    @AppStorage("appLang") var lang: String = "en"
    @AppStorage("phoneNumber") var phoneNumber: String = ""
    @State private var currentStatus: String = ""
    @State private var isLoading: Bool = true
    @State private var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.0, longitude: 35.0), span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))
    @State private var trackingMarkers: [TrackingMarker] = []
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                if isLoading { ProgressView(t("Checking system...", "Sistem kontrol ediliyor...", lang: lang)) }
                else if currentStatus == "" { Text(t("No active requests.", "Aktif talep yok.", lang: lang)) }
                else {
                    if currentStatus == "Dispatched" && !trackingMarkers.isEmpty {
                        Map(coordinateRegion: $region, annotationItems: trackingMarkers) { marker in
                            MapAnnotation(coordinate: marker.coordinate) { Image(systemName: marker.isTruck ? "truck.box.fill" : "person.fill").foregroundColor(marker.isTruck ? .blue : .red).font(.title).shadow(radius: 3).scaleEffect(marker.isTruck ? 1.2 : 1.0) }
                        }.frame(height: 250).cornerRadius(15).padding(.horizontal).shadow(radius: 5)
                    }
                    
                    VStack(spacing: 15) {
                        if currentStatus == "Pending" { Image(systemName: "hourglass.circle.fill").font(.system(size: 80)).foregroundColor(.orange); Text(t("Request Received", "Talep Alındı", lang: lang)).font(.title2).bold(); Text(t("Waiting for admin approval.", "Onay bekleniyor.", lang: lang)).foregroundColor(.gray) }
                        else if currentStatus == "Dispatched" { Text(t("Teams Dispatched!", "Ekipler Yola Çıktı!", lang: lang)).font(.title2).bold().foregroundColor(.blue); Text(t("Relief teams are on their way.", "Yardım ekipleri size doğru yola çıktı.", lang: lang)).multilineTextAlignment(.center).padding(.horizontal).foregroundColor(.gray) }
                        else { Image(systemName: "checkmark.seal.fill").font(.system(size: 80)).foregroundColor(.green); Text(t("Problem Resolved!", "Sorun Çözüldü!", lang: lang)).font(.largeTitle).bold() }
                    }
                }
                Spacer()
                Button(t("Refresh Tracker", "Takibi Yenile", lang: lang)) { checkStatusByPhone() }.padding().background(Color.blue.opacity(0.1)).cornerRadius(10).padding(.bottom, 20)
            }.navigationTitle(t("My Status", "Durumum", lang: lang)).onAppear { checkStatusByPhone() }
        }
    }
    
    func checkStatusByPhone() {
        isLoading = true
        guard let url = URL(string: "http://127.0.0.1:8000/users/\(phoneNumber)/requests") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data else { DispatchQueue.main.async { self.isLoading = false }; return }
            if let requests = try? JSONDecoder().decode([FetchedRequest].self, from: data) {
                DispatchQueue.main.async {
                    self.isLoading = false
                    if let latest = requests.last {
                        self.currentStatus = latest.status
                        if latest.status == "Dispatched", let lat = latest.latitude, let lon = latest.longitude {
                            self.trackingMarkers = [TrackingMarker(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), isTruck: false), TrackingMarker(coordinate: CLLocationCoordinate2D(latitude: lat + 0.005, longitude: lon - 0.005), isTruck: true)]
                            self.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat + 0.0025, longitude: lon - 0.0025), span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015))
                        }
                    } else { self.currentStatus = "" }
                }
            } else { DispatchQueue.main.async { self.isLoading = false } }
        }.resume()
    }
}

struct ProfileView: View {
    @AppStorage("appLang") var lang: String = "en"
    @AppStorage("userName") var userName: String = ""
    @AppStorage("phoneNumber") var phoneNumber: String = ""
    @AppStorage("userPassword") var userPassword: String = ""
    @AppStorage("bloodType") var bloodType: String = "Unknown"
    @AppStorage("medicalInfo") var medicalInfo: String = ""
    @AppStorage("isDarkMode") var isDarkMode: Bool = false
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(t("Account Details", "Hesap Detayları", lang: lang))) { Text(t("Name: ", "İsim: ", lang: lang) + userName).foregroundColor(.gray); Text(t("Phone: ", "Tel: ", lang: lang) + phoneNumber).foregroundColor(.gray) }
                Section(header: Text(t("Medical Information", "Sağlık Bilgileri", lang: lang))) {
                    Picker(t("Blood Type", "Kan Grubu", lang: lang), selection: $bloodType) { ForEach(["Unknown", "A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"], id: \.self) { Text($0) } }
                    TextField(t("Medical Info (e.g., Asthma)", "Sağlık Notu (örn: Astım)", lang: lang), text: $medicalInfo, axis: .vertical).lineLimit(3...6)
                }
                Section(header: Text(t("App Settings", "Ayarlar", lang: lang))) {
                    Toggle(t("Enable Dark Mode", "Karanlık Mod", lang: lang), isOn: $isDarkMode)
                    Menu { Button("English") { lang = "en" }; Button("Türkçe") { lang = "tr" } } label: { HStack { Text(t("Language", "Dil", lang: lang)); Spacer(); Text(lang == "en" ? "English" : "Türkçe").foregroundColor(.gray) } }
                }
                Section {
                    Button(action: {
                        NetworkManager.loginOrRegister(phone: phoneNumber, pass: userPassword, name: userName, blood: bloodType, medical: medicalInfo) { _, _, _, _, _ in }
                        isLoggedIn = false; userPassword = ""; userName = ""; phoneNumber = ""; bloodType = "Unknown"; medicalInfo = ""
                    }) { Text(t("Log Out / Save Info", "Çıkış Yap / Kaydet", lang: lang)).bold().foregroundColor(.red).frame(maxWidth: .infinity, alignment: .center) }
                }
            }.navigationTitle(t("Profile", "Profil", lang: lang))
        }
    }
}

// MARK: - 7. Admin Views
struct AdminDashboardView: View {
    @AppStorage("appLang") var lang: String = "en"
    @AppStorage("isAdminLoggedIn") var isAdminLoggedIn: Bool = false
    @StateObject var network = AdminNetworkManager()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TabView {
                AdminMapView(network: network).tabItem { Label(t("Map View", "Harita", lang: lang), systemImage: "map.fill") }
                AdminListView(network: network).tabItem { Label(t("List View", "Liste", lang: lang), systemImage: "list.bullet.rectangle.portrait.fill") }
            }
            Button(action: { isAdminLoggedIn = false }) {
                Image(systemName: "rectangle.portrait.and.arrow.right.fill").font(.system(size: 24)).foregroundColor(.red).padding(10).background(Color.white).clipShape(Circle()).shadow(radius: 4)
            }.padding(.top, 50).padding(.trailing, 20)
        }.onAppear { network.fetchAllRequests() }
    }
}

struct AdminMapView: View {
    @AppStorage("appLang") var lang: String = "en"
    @ObservedObject var network: AdminNetworkManager
    @State private var selectedRequest: FetchedRequest? = nil
    @State private var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.0, longitude: 35.0), span: MKCoordinateSpan(latitudeDelta: 12.0, longitudeDelta: 12.0))

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Map(coordinateRegion: $region, annotationItems: network.requests) { req in
                MapAnnotation(coordinate: CLLocationCoordinate2D(latitude: req.latitude ?? 0, longitude: req.longitude ?? 0)) {
                    Image(systemName: req.status == "Dispatched" ? "truck.box.fill" : "mappin.circle.fill").foregroundColor(req.status == "Dispatched" ? .blue : .red).font(.title).onTapGesture { selectedRequest = req }
                }
            }
            .sheet(item: $selectedRequest) { req in
                VStack(spacing: 15) {
                    Text(t(req.category, translatedCategory(req.category), lang: lang)).font(.title2).bold()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Image(systemName: "cross.case.fill").foregroundColor(.red); Text(t("Victim Profile", "Kişi Profili", lang: lang)).font(.headline) }
                        Text(t("Name: ", "İsim: ", lang: lang) + "\(req.full_name ?? "Unknown")")
                        Text(t("Phone: ", "Tel: ", lang: lang) + "\(req.user_id ?? "Unknown")")
                        HStack { Text(t("Blood Type:", "Kan Grubu:", lang: lang)).bold(); Text(req.blood_type ?? "Unknown").foregroundColor(.red).bold() }
                        Text(t("Medical Info: ", "Sağlık Notu: ", lang: lang) + "\(req.medical_info ?? "None")").font(.subheadline).foregroundColor(.secondary)
                    }.padding().frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.1)).cornerRadius(10)
                    
                    Text(t("Request:", "Talep:", lang: lang)).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    Text(req.description).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom)
                    
                    if req.status == "Pending" {
                        Button(t("Dispatch Teams", "Ekipleri Çıkar", lang: lang)) { network.updateStatus(id: req.id, newStatus: "Dispatched"); selectedRequest = nil }.padding().frame(maxWidth: .infinity).background(Color.blue).foregroundColor(.white).cornerRadius(10)
                    }
                    Button(t("Resolve Problem", "Çözüldü İşaretle", lang: lang)) { network.deleteRequest(id: req.id); selectedRequest = nil }.padding().frame(maxWidth: .infinity).background(Color.green).foregroundColor(.white).cornerRadius(10)
                }.padding().presentationDetents([.medium, .large])
            }
            Button(action: { network.fetchAllRequests() }) {
                Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 34)).foregroundColor(.blue).padding(10).background(Color.white).clipShape(Circle()).shadow(radius: 4)
            }.padding(.top, 110).padding(.trailing, 20)
        }
    }
    func translatedCategory(_ cat: String) -> String { let dict = ["Housing": "Barınma", "Food": "Erzak", "Health": "Sağlık", "Medicine": "İlaç", "Transport": "Ulaşım", "Other": "Diğer"]; return dict[cat] ?? cat }
}

struct AdminListView: View {
    @AppStorage("appLang") var lang: String = "en"
    @ObservedObject var network: AdminNetworkManager
    @State private var statusFilter = "All"
    @State private var categoryFilter = "All"
    
    let categories = ["All", "Housing", "Food", "Health", "Medicine", "Transport", "Other"]
    let statuses = ["All", "Pending", "Dispatched"]
    
    var filteredAndSortedRequests: [FetchedRequest] {
        let filtered = network.requests.filter { req in
            let matchStatus = (statusFilter == "All") || (req.status == statusFilter)
            let matchCategory = (categoryFilter == "All") || (req.category == categoryFilter)
            return matchStatus && matchCategory
        }
        return filtered.sorted { r1, r2 in
            if r1.status == "Pending" && r2.status != "Pending" { return true }
            if r1.status != "Pending" && r2.status == "Pending" { return false }
            return false
        }
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 15) {
                        HStack { Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundColor(.blue); Picker("Status", selection: $statusFilter) { ForEach(statuses, id: \.self) { Text(t($0, translatedStatus($0), lang: lang)) } }.pickerStyle(MenuPickerStyle()) }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.blue.opacity(0.1)).cornerRadius(10)
                        HStack { Image(systemName: "tag.fill").foregroundColor(.blue); Picker("Category", selection: $categoryFilter) { ForEach(categories, id: \.self) { Text(t($0, translatedCategory($0), lang: lang)) } }.pickerStyle(MenuPickerStyle()) }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.blue.opacity(0.1)).cornerRadius(10)
                    }.padding(.horizontal).padding(.vertical, 10)
                }
                Divider()
                
                List(filteredAndSortedRequests) { req in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text(t(req.category, translatedCategory(req.category), lang: lang)).font(.headline); Spacer(); Text(t(req.status, translatedStatus(req.status), lang: lang)).font(.caption).bold().padding(.vertical, 4).padding(.horizontal, 8).background(statusColor(req.status).opacity(0.2)).foregroundColor(statusColor(req.status)).cornerRadius(8) }
                        HStack { Text(t("Name: ", "İsim: ", lang: lang) + "\(req.full_name ?? "Unknown")").font(.subheadline).foregroundColor(.gray); Spacer(); if let blood = req.blood_type, blood != "Unknown", blood != "" { Text(blood).font(.caption).bold().padding(.horizontal, 6).padding(.vertical, 2).background(Color.red).foregroundColor(.white).cornerRadius(6) } }
                        HStack { Text(t("Phone: ", "Tel: ", lang: lang) + "\(req.user_id ?? "Unknown")").font(.caption).foregroundColor(.gray); Spacer(); if let lat = req.latitude, let lon = req.longitude { HStack(spacing: 2) { Image(systemName: "mappin.and.ellipse"); Text(String(format: "%.4f, %.4f", lat, lon)) }.font(.caption2).foregroundColor(.blue) } }
                        
                        if let medInfo = req.medical_info, medInfo != "None", !medInfo.isEmpty {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "cross.case.fill").foregroundColor(.red).padding(.top, 2)
                                VStack(alignment: .leading, spacing: 4) { Text(t("Medical Alert", "Sağlık Uyarısı", lang: lang)).font(.caption).bold().foregroundColor(.red); Text(medInfo).font(.caption).foregroundColor(.primary) }
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.15)).cornerRadius(8)
                        }
                        Text("\"\(req.description)\"").font(.body).italic().foregroundColor(.secondary).lineLimit(3)
                        
                        HStack {
                            if req.status == "Pending" { Button(action: { network.updateStatus(id: req.id, newStatus: "Dispatched") }) { Label(t("Dispatch", "Ekipleri Çıkar", lang: lang), systemImage: "truck.box.fill") }.buttonStyle(.borderedProminent).tint(.blue) }
                            Button(action: { network.deleteRequest(id: req.id) }) { Label(t("Resolve", "Çözüldü", lang: lang), systemImage: "checkmark.seal.fill") }.buttonStyle(.borderedProminent).tint(.green)
                        }.padding(.top, 5)
                    }.padding(.vertical, 5)
                }.refreshable { network.fetchAllRequests() }
            }.navigationTitle(t("Triage Dashboard", "Kriz Masası", lang: lang))
        }
    }
    func statusColor(_ status: String) -> Color { if status == "Pending" { return .orange }; if status == "Dispatched" { return .blue }; return .green }
    func translatedCategory(_ cat: String) -> String { let dict = ["Housing": "Barınma", "Food": "Erzak", "Health": "Sağlık", "Medicine": "İlaç", "Transport": "Ulaşım", "Other": "Diğer"]; return dict[cat] ?? cat }
    func translatedStatus(_ stat: String) -> String { let dict = ["Pending": "Bekliyor", "Dispatched": "Yolda", "Resolved": "Çözüldü"]; return dict[stat] ?? stat }
}

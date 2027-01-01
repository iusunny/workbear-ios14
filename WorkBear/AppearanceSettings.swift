import UIKit
import AVFoundation
import Photos
import Network

// MARK: - Apple TV 航拍轮播
// 老板 2027-01-01 定：背景加「航拍」选项，Apple TV 航拍视频接口所有视频轮播，
// 界面按画的设计图：预览在上、最近使用、画面来源四格（本地图片/本地视频/
// 在线链接/航拍轮播）、仅 WiFi 开关、当前航拍+换一段、声音、片段、
// 背景变暗、填充方式、字体、字号、纯色背景。
//
// 航拍清单运行时向 Apple 的 entries.json 拉（tvOS 11 清单），拉到的清单
// 存本地，下次直接用。拉不到就用内置兜底几段，都是 Apple 官方视频地址，
// 不至于黑屏。
//
// 2027-01-01 老板实测只有 Hong Kong 能播：清单里每段有多个版本，
// url-1080-H264 是最老的一版，文件在 sylvan.apple.com/Videos/ 老目录，
// Apple 已删掉大半，只剩 Hong Kong 那种老式 6Mbps 文件还活着，所以
// 轮播时其余段全失败跳过、只有 Hong Kong 播得出来。改成优先挑
// url-1080-SDR（1080p HEVC，文件在 /Aerials/2x/Videos/ 现行目录，
// iPhone 12 Pro 硬解没问题），老 H264 只作最后兜底。缓存清单换新钥匙，
// 手机里存的旧清单直接作废、重新拉。

extension Notification.Name {
    static let wbAerialChanged = Notification.Name("wb.aerialChanged")
}

enum WBAerial {
    struct Item: Codable {
        var name: String
        var url: String
    }

    private static let d = UserDefaults.standard
    /// 全量清单来源，有多少拉多少、合并去重（2027-01-01 老板定）：
    /// 最新 tvOS / macOS 清单（tar 包里 entries.json，段数最多）、
    /// tvOS13 清单、tvOS11 entries.json、tvOS10 老清单。
    /// 哪个拉到算哪个，全拉到合并后一百多段。
    private static let manifestURLs = [
        "https://sylvan.apple.com/itunes-assets/Aerials126/v4/c0/45/d9/c045d9d0-9606-1535-62fe-189edb4f79eb/resources-atv-23J-2.tar",
        "https://sylvan.apple.com/itunes-assets/Aerials126/v4/82/2e/34/822e344c-f5d2-878c-3d56-508d5b09ed61/resources-27-0-1.tar",
        "https://sylvan.apple.com/Aerials/resources-13.tar",
        "https://sylvan.apple.com/Aerials/2x/entries.json",
        "http://a1.phobos.apple.com/us/r1000/000/Features/atv/AutumnResources/videos/entries.json",
    ]

    /// 内置兜底：tvOS 15 全量 89 段（1080p HEVC 现行目录），
    /// 清单全拉不到时也有 89 段轮播，不黑屏
    static let fallback: [Item] = [
        Item(name: "Seals", url: "https://sylvan.apple.com/Aerials/2x/Videos/SE_A016_C009_SDR_20190717_SDR_2K_HEVC.mov"),
        Item(name: "Southern California to Baja", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A114_C001_0305OT_v10_SDR_FINAL_22062018_SDR_2K_HEVC.mov"),
        Item(name: "Greenland", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GL_G002_C002_PSNK_v03_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Korea and Japan Night", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT026_363A_103NC_E1027_KOREA_JAPAN_NIGHT_v18_SDR_PS_20180907_SDR_2K_HEVC.mov"),
        Item(name: "Palau Jellies", url: "https://sylvan.apple.com/Aerials/2x/Videos/PA_A001_C007_SDR_20190717_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A008_C004_ALTB_ED_FROM_FLAME_RETIME_v46_SDR_PS_20180917_SDR_2K_HEVC.mov"),
        Item(name: "London", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_L007_C007_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Africa Night", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT312_162NC_139M_1041_AFRICA_NIGHT_v14_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_CH_C002_C005_PSNK_v05_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Greenland", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GL_G004_C010_PSNK_v04_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Palau Coral", url: "https://sylvan.apple.com/Aerials/2x/Videos/PA_A004_C003_SDR_20190719_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A005_C009_PSNK_ALT_v09_SDR_PS_201809134_SDR_2K_HEVC.mov"),
        Item(name: "Sahara and Italy", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A009_C001_010181A_v09_SDR_PS_FINAL_20180725_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A011_C003_DGRN_LNFIX_STAB_v57_SDR_PS_20181002_SDR_2K_HEVC.mov"),
        Item(name: "Kelp", url: "https://sylvan.apple.com/Aerials/2x/Videos/KP_A010_C002_SDR_20190717_SDR_2K_HEVC.mov"),
        Item(name: "New York", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_N013_C004_PS_v01_SDR_PS_20180925_F1970F7193_SDR_2K_HEVC.mov"),
        Item(name: "Italy to Asia", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT329_113NC_396B_1105_ITALY_v03_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A006_C004_v01_SDR_FINAL_PS_20180730_SDR_2K_HEVC.mov"),
        Item(name: "Caribbean", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A105_C002_v06_SDR_FINAL_25062018_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A013_C012_0122D6_CC_v01_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Barracuda", url: "https://sylvan.apple.com/Aerials/2x/Videos/BO_A018_C029_SDR_20190812_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_CH_C007_C004_PSNK_v02_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "North America Aurora", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT314_139M_170NC_NORTH_AMERICA_AURORA__COMP_v22_SDR_20181206_v12CC_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A006_C008_PSNK_ALL_LOGOS_v10_SDR_PS_FINAL_20180801_SDR_2K_HEVC.mov"),
        Item(name: "Dubai", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_DB_D011_C010_PSNK_DENOISE_v19_SDR_PS_20180914_SDR_2K_HEVC.mov"),
        Item(name: "West Africa to the Alps", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A001_C004_1207W5_v23_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "Iran and Afghanistan", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A083_C002_1130KZ_v04_SDR_PS_FINAL_20180725_SDR_2K_HEVC.mov"),
        Item(name: "Palau Jellies", url: "https://sylvan.apple.com/Aerials/2x/Videos/PA_A002_C009_SDR_20190730_ALT01_SDR_2K_HEVC.mov"),
        Item(name: "Caribbean Day", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT308_139K_142NC_CARIBBEAN_DAY_v09_SDR_FINAL_22062018_SDR_2K_HEVC.mov"),
        Item(name: "Hawaii", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_H012_C009_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Greenland", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GL_G010_C006_PSNK_NOSUN_v12_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "California to Vegas", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT306_139NC_139J_3066_CALI_TO_VEGAS_v08_SDR_PS_20180824_SDR_2K_HEVC.mov"),
        Item(name: "New York", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_N008_C009_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Los Angeles", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LA_A009_C009_PSNK_v02_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "London", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_L012_c002_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Hawaii", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_H004_C009_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Caribbean", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A108_C001_v09_SDR_FINAL_22062018_SDR_2K_HEVC.mov"),
        Item(name: "Ireland to Asia", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT329_117NC_401C_1037_IRELAND_TO_ASIA_v48_SDR_PS_FINAL_20180725_F0F6300_SDR_2K_HEVC.mov"),
        Item(name: "Dubai", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_DB_D008_C010_PSNK_v21_SDR_PS_20180914_F0F16157_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_C003_C003_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Palau Jellies", url: "https://sylvan.apple.com/Aerials/2x/Videos/PA_A010_C007_SDR_20190717_SDR_2K_HEVC.mov"),
        Item(name: "Hong Kong", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_HK_B005_C011_PSNK_v16_SDR_PS_20180914_SDR_2K_HEVC.mov"),
        Item(name: "Hawaii", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_H005_C012_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT329_113NC_396B_1105_CHINA_v04_SDR_FINAL_20180706_F900F2700_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A015_C018_0128ZS_v03_SDR_PS_FINAL_20180709__SDR_2K_HEVC.mov"),
        Item(name: "Nile Delta", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A050_C004_1027V8_v16_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "Dubai", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_DB_D002_C003_PSNK_v04_SDR_PS_20180914_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_CH_C007_C011_PSNK_v02_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Sea Stars", url: "https://sylvan.apple.com/Aerials/2x/Videos/BO_A012_C031_SDR_20190726_SDR_2K_HEVC.mov"),
        Item(name: "New Zealand", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A105_C003_0212CT_FLARE_v10_SDR_PS_FINAL_20180711_SDR_2K_HEVC.mov"),
        Item(name: "Liwa", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LW_L001_C003__PSNK_DENOISE_v04_SDR_PS_FINAL_20180803_SDR_2K_HEVC.mov"),
        Item(name: "Hong Kong", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_HK_H004_C010_PSNK_v08_SDR_PS_20181009_SDR_2K_HEVC.mov"),
        Item(name: "South Africa to North Asia", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A351_C001_v06_SDR_PS_20180725_SDR_2K_HEVC.mov"),
        Item(name: "Bumpheads", url: "https://sylvan.apple.com/Aerials/2x/Videos/BO_A014_C008_SDR_20190719_SDR_2K_HEVC.mov"),
        Item(name: "Atlantic Ocean to Spain and France", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A001_C001_120530_v04_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A006_C003_1219EE_CC_v01_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Dubai", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_DB_D001_C001_PSNK_v06_SDR_PS_20180824_SDR_2K_HEVC.mov"),
        Item(name: "Jacks", url: "https://sylvan.apple.com/Aerials/2x/Videos/BO_A014_C023_SDR_20190717_F240F3709_SDR_2K_HEVC.mov"),
        Item(name: "New York", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_N008_C003_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Antarctica", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT110_112NC_364D_1054_AURORA_ANTARTICA__COMP_FINAL_v34_PS_SDR_20181107_SDR_2K_HEVC.mov"),
        Item(name: "London", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_L010_C006_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_1223LV_FLARE_v21_SDR_PS_FINAL_20180709_F0F5700_SDR_2K_HEVC.mov"),
        Item(name: "Africa and the Middle East", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A103_C002_0205DG_v12_SDR_FINAL_20180706_SDR_2K_HEVC.mov"),
        Item(name: "New York", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_N003_C006_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_C001_C005_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A008_C007_011550_CC_v01_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "New York Night", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT307_136NC_134K_8277_NY_NIGHT_01_v25_SDR_PS_20180907_SDR_2K_HEVC.mov"),
        Item(name: "London", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_L004_C011_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Hawaii", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_H004_C007_PS_v02_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Hong Kong", url: "https://sylvan.apple.com/Aerials/2x/Videos/HK_H004_C013_2K_SDR_HEVC.mov"),
        Item(name: "Dubai", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_DB_D001_C005_COMP_PSNK_v12_SDR_PS_20180912_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A012_C014_1223PT_v53_SDR_PS_FINAL_20180709_F0F8700_SDR_2K_HEVC.mov"),
        Item(name: "Hawaii", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_H007_C003_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Hong Kong", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_HK_H004_C008_PSNK_v19_SDR_PS_20180914_SDR_2K_HEVC.mov"),
        Item(name: "San Francisco", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_A007_C017_01156B_v02_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Liwa", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_LW_L001_C006_PSNK_DENOISE_v02_SDR_PS_FINAL_20180709_SDR_2K_HEVC.mov"),
        Item(name: "Australia", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_GMT060_117NC_363D_1034_AUSTRALIA_v35_SDR_PS_FINAL_20180731_SDR_2K_HEVC.mov"),
        Item(name: "China", url: "https://sylvan.apple.com/Aerials/2x/Videos/comp_C004_C003_PS_v01_SDR_PS_20180925_SDR_2K_HEVC.mov"),
        Item(name: "Humpback Whale", url: "https://sylvan.apple.com/Aerials/2x/Videos/g201_WH_D004_L014_SDR_20191031_SDR_2K_HEVC.mov"),
        Item(name: "California Dolphins", url: "https://sylvan.apple.com/Aerials/2x/Videos/DL_B002_C011_SDR_20191122_SDR_2K_HEVC.mov"),
        Item(name: "Tahiti Waves", url: "https://sylvan.apple.com/Aerials/2x/Videos/g201_TH_803_A001_8_SDR_20191031_SDR_2K_HEVC.mov"),
        Item(name: "Tahiti Waves", url: "https://sylvan.apple.com/Aerials/2x/Videos/g201_TH_804_A001_8_SDR_20191031_SDR_2K_HEVC.mov"),
        Item(name: "Red Sea Coral", url: "https://sylvan.apple.com/Aerials/2x/Videos/RS_A008_C010_SDR_20191218_SDR_2K_HEVC.mov"),
        Item(name: "Cownose Rays", url: "https://sylvan.apple.com/Aerials/2x/Videos/MEX_A006_C008_SDR_20190923_SDR_2K_HEVC.mov"),
        Item(name: "California Kelp Forest", url: "https://sylvan.apple.com/Aerials/2x/Videos/g201_CA_A016_C002_SDR_20191114_SDR_2K_HEVC.mov"),
        Item(name: "Alaskan Jellies", url: "https://sylvan.apple.com/Aerials/2x/Videos/g201_AK_A003_C014_SDR_20191113_SDR_2K_HEVC.mov"),
        Item(name: "Gray Reef Sharks", url: "https://sylvan.apple.com/Aerials/2x/Videos/FK_U009_C004_SDR_20191220_SDR_2K_HEVC.mov"),
        Item(name: "Costa Rica Dolphins", url: "https://sylvan.apple.com/Aerials/2x/Videos/CR_A009_C007_SDR_20191113_SDR_2K_HEVC.mov"),
        Item(name: "Alaskan Jellies", url: "https://sylvan.apple.com/Aerials/2x/Videos/AK_A004_C012_SDR_20191217_SDR_2K_HEVC.mov"),
    ]

    static var playlist: [Item] {
        get {
            // V2：旧钥匙 wb.aerialPlaylist 存的是挑了老 H264 版的清单，
            // 大半文件已被 Apple 删除，直接作废不用
            if let data = d.data(forKey: "wb.aerialPlaylistV2"),
               let list = try? JSONDecoder().decode([Item].self, from: data),
               !list.isEmpty {
                return list
            }
            return fallback
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                d.set(data, forKey: "wb.aerialPlaylistV2")
                d.removeObject(forKey: "wb.aerialPlaylist")
            }
        }
    }

    static var currentIndex: Int {
        get {
            let list = playlist
            let i = d.integer(forKey: "wb.aerialIndex")
            return list.isEmpty ? 0 : ((i % list.count) + list.count) % list.count
        }
        set { d.set(newValue, forKey: "wb.aerialIndex") }
    }

    static var current: Item? {
        let list = playlist
        guard !list.isEmpty else { return nil }
        return list[currentIndex]
    }

    /// 仅 WiFi 播放航拍，默认开，怕费流量
    static var wifiOnly: Bool {
        get { d.object(forKey: "wb.aerialWifiOnly") == nil
            ? true : d.bool(forKey: "wb.aerialWifiOnly") }
        set {
            d.set(newValue, forKey: "wb.aerialWifiOnly")
            WBAerialPlayer.shared.refreshPlayback()
            notifyChanged()
        }
    }

    // MARK: 网络状态（WiFi 还是流量）
    private static let monitor = NWPathMonitor()
    private static var monitorStarted = false
    private(set) static var isWiFi = false
    private(set) static var isOnline = false

    static func startMonitorIfNeeded() {
        guard !monitorStarted else { return }
        monitorStarted = true
        monitor.pathUpdateHandler = { path in
            DispatchQueue.main.async {
                let wifi = path.usesInterfaceType(.wifi)
                let online = path.status == .satisfied
                let changed = wifi != isWiFi || online != isOnline
                isWiFi = wifi
                isOnline = online
                if changed {
                    WBAerialPlayer.shared.refreshPlayback()
                    notifyChanged()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "wb.aerial.network"))
    }

    /// 现在能不能播航拍（仅 WiFi 开着且没连 WiFi 就不播）
    static var canPlayNow: Bool {
        !wifiOnly || isWiFi
    }

    static var statusText: String {
        if !canPlayNow { return "仅 WiFi 播放航拍，现在没连 WiFi，航拍先停着" }
        if !isOnline { return "没网，航拍播不了，连上网自动播" }
        return ""
    }

    static func notifyChanged() {
        NotificationCenter.default.post(name: .wbAerialChanged, object: nil)
    }

    /// 手动换一段 / 播完自动换下一段。expected 是当前正在播的那段下标，
    /// 预览和聊天页共用一个播放器，只会换一次，不会跳两段。
    static func advance(from expected: Int? = nil) {
        let list = playlist
        guard list.count > 1 else { return }
        if let expected = expected, expected != currentIndex { return }
        currentIndex = (currentIndex + 1) % list.count
        // 换段只换播放器里的段，不 bump bgVersion：不然所有背景层
        // 都会 detach/reattach 重挂一遍，切换瞬间闪一下还卡。
        // 外观页的当前航拍文字靠 wbAerialChanged 刷新。
        WBAerialPlayer.shared.loadCurrent()
        notifyChanged()
    }

    // MARK: 拉清单（全量：所有来源一起拉，合并去重）
    private static var fetching = false
    static func fetchPlaylistIfNeeded() {
        startMonitorIfNeeded()
        guard !fetching else { return }
        // 拉到过全量清单且不到一天，不重复拉，省流量
        let last = d.double(forKey: "wb.aerialFetchedAt")
        if playlist.count > fallback.count,
           Date().timeIntervalSince1970 - last < 24 * 3600 { return }
        fetching = true
        let group = DispatchGroup()
        var perSource: [[Item]] = Array(repeating: [], count: manifestURLs.count)
        let lock = NSLock()
        for (i, s) in manifestURLs.enumerated() {
            guard let url = URL(string: s) else { continue }
            group.enter()
            var req = URLRequest(url: url, timeoutInterval: 30)
            req.setValue("AppleTV/11.0", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                defer { group.leave() }
                guard var data = data else { return }
                if s.hasSuffix(".tar") {
                    guard let json = extractEntriesJSON(from: data) else { return }
                    data = json
                }
                guard let obj = try? JSONSerialization.jsonObject(with: data)
                else { return }
                var items: [Item] = []
                collect(from: obj, into: &items)
                lock.lock(); perSource[i] = items; lock.unlock()
            }.resume()
        }
        group.notify(queue: .main) {
            fetching = false
            var seen = Set<String>()
            var items: [Item] = []
            for list in perSource {
                for item in list where seen.insert(item.url).inserted {
                    items.append(item)
                }
            }
            // 至少比内置全量兜底多才换，免得只拉到半份把好的覆盖了
            guard items.count > fallback.count else { return }
            let oldCurrentURL = current?.url
            playlist = items
            d.set(Date().timeIntervalSince1970, forKey: "wb.aerialFetchedAt")
            if let old = oldCurrentURL,
               let idx = items.firstIndex(where: { $0.url == old }) {
                currentIndex = idx
            } else if currentIndex >= items.count {
                currentIndex = 0
            }
            if WBAppearance.bgKind == "aerial" {
                WBAerialPlayer.shared.loadCurrent()
            }
            notifyChanged()
        }
    }

    /// tar 包里抠 entries.json（ustar 格式，512 字节一块）
    private static func extractEntriesJSON(from tar: Data) -> Data? {
        var offset = 0
        while offset + 512 <= tar.count {
            let header = tar.subdata(in: offset..<(offset + 512))
            func field(_ r: Range<Int>) -> String {
                let bytes = header.subdata(in: r).prefix { $0 != 0 }
                return String(bytes: bytes, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespaces) ?? ""
            }
            var name = field(0..<100)
            let prefix = field(345..<500)
            if !prefix.isEmpty { name = prefix + "/" + name }
            let size = Int(field(124..<136), radix: 8) ?? 0
            if name.hasSuffix("entries.json"), size > 0,
               offset + 512 + size <= tar.count {
                return tar.subdata(in: (offset + 512)..<(offset + 512 + size))
            }
            if name.isEmpty && size == 0 { break }
            offset += 512 + ((size + 511) / 512) * 512
        }
        return nil
    }

    /// 清单结构各版本不一样，递归找带视频地址的字典。
    /// 版本优先 url-1080-SDR（1080p HEVC，现行目录、文件小一半），
    /// 老 url-1080-H264（/Videos/ 老目录，大半已被 Apple 删除，
    /// 只剩 Hong Kong 等少数能播）只作兜底，tvOS10 的 url 最后。
    private static func collect(from obj: Any, into items: inout [Item]) {
        if let dict = obj as? [String: Any] {
            let urlKeys = ["url-1080-SDR", "url-1080-H264", "url"]
            if let key = urlKeys.first(where: { dict[$0] is String }),
               let url = dict[key] as? String,
               url.hasPrefix("http"), url.contains(".mov") {
                let name = (dict["accessibilityLabel"] as? String)
                    ?? (dict["name"] as? String) ?? "Apple TV 航拍"
                items.append(Item(name: name, url: url))
            }
            for value in dict.values { collect(from: value, into: &items) }
        } else if let arr = obj as? [Any] {
            for value in arr { collect(from: value, into: &items) }
        }
    }
}

/// 航拍共用播放器：预览和聊天页看的是同一个播放器、同一段画面，
/// 只拉一份流，不费双倍流量，也不会两边播的段对不上。
///
/// 2027-01-01 老板实测播完一段就卡住：旧版是单段 AVPlayer，播完才
/// 临时 replaceCurrentItem 去拉下一段，网络一慢就停在最后一帧等缓冲。
/// 改成 AVQueuePlayer 队列：当前段播着的时候，下一段已经排在队列里
/// 后台预加载，播完队列自己丝滑接上，不等、不黑、不卡。手动「换一段」
/// 也是直接跳到预加载好的那段。换段不通知背景层重挂（见 advance）。
final class WBAerialPlayer {
    static let shared = WBAerialPlayer()
    let player = AVQueuePlayer()
    private var currentItemRef: AVPlayerItem?
    private var nextItemRef: AVPlayerItem?
    private var loadedIndex = -1
    private var loadedURL = ""
    private var nextIndex = -1
    private var nextURL = ""
    /// 下一段预加载失败时跳过几段再预加载，免得反复拉同一段死的
    private var nextSkip = 0
    private var failureCount = 0
    private var stallWork: DispatchWorkItem?
    private var observers: [ObjectIdentifier: [NSObjectProtocol]] = [:]
    private var statusObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private(set) var layerCount = 0

    private init() {
        player.isMuted = true
        player.actionAtItemEnd = .advance
        // 航拍文件大，别等攒够缓冲才播，有画面就先动起来
        player.automaticallyWaitsToMinimizeStalling = false
        NotificationCenter.default.addObserver(
            self, selector: #selector(resumeIfNeeded),
            name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(resumeIfNeeded),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(resumeIfNeeded),
            name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        // 保险丝：老板实测播完不切、卡在最后一帧，回 App 还重播同段，
        // 说明单靠播完通知不可靠。盯着进度，快到结尾就主动切到
        // 预加载好的下一段；已经播完停住的也立刻切，不重播同段。
        player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main) { [weak self] _ in
            self?.checkNearEnd()
        }
    }

    /// 当前段快播完/已播完就切下一段（预加载好的直接接上）
    private func checkNearEnd() {
        guard WBAerial.canPlayNow,
              UIApplication.shared.applicationState != .background,
              WBAppearance.bgKind == "aerial",
              let item = currentItemRef, player.currentItem === item
        else { return }
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else { return }
        let remaining = duration - item.currentTime().seconds
        if remaining <= 0.05 {
            handleEnded(item, index: loadedIndex)
        } else if remaining <= 0.4, nextItemRef?.status == .readyToPlay {
            // 下一段已经预加载好，提前零点几秒切，画面无缝接上
            handleEnded(item, index: loadedIndex)
        }
    }

    func registerLayer() {
        layerCount += 1
        loadCurrent()
        refreshPlayback()
    }

    func unregisterLayer() {
        // 页面切换不停播：去搜索/设置/私聊航拍接着播，声音画面不断。
        // 只有退后台/锁屏才停（refreshPlayback 里判断）。
        layerCount = max(0, layerCount - 1)
    }

    private func makeItem(url: URL) -> AVPlayerItem {
        let item = AVPlayerItem(url: url)
        // 预加载时多攒一点，切换瞬间直接有画面、不等缓冲
        item.preferredForwardBufferDuration = 12
        return item
    }

    func loadCurrent() {
        WBAerial.fetchPlaylistIfNeeded()
        guard let item = WBAerial.current, let url = URL(string: item.url)
        else { return }
        // 已经在播这一段（页面来回切、清单更新校准下标）：不重载，
        // 只把预加载的下一段对齐
        if player.currentItem === currentItemRef, loadedURL == item.url {
            loadedIndex = WBAerial.currentIndex
            ensureNext()
            refreshPlayback()
            return
        }
        // 手动换一段 / 失败跳段，目标正是预加载好的下一段：
        // 直接跳过去，画面立刻接上，不重新拉流
        if let next = nextItemRef, nextURL == item.url,
           player.items().contains(next) {
            player.advanceToNextItem()
            adoptNextAsCurrent()
            ensureNext()
            refreshPlayback()
            return
        }
        rebuild(item: item, url: url, index: WBAerial.currentIndex)
    }

    private func rebuild(item: WBAerial.Item, url: URL, index: Int) {
        stallWork?.cancel()
        for id in Array(observers.keys) { removeObservers(id: id) }
        player.removeAllItems()
        currentItemRef = nil
        nextItemRef = nil
        nextIndex = -1
        nextURL = ""
        nextSkip = 0
        loadedURL = item.url
        loadedIndex = index
        let playerItem = makeItem(url: url)
        currentItemRef = playerItem
        player.insert(playerItem, after: nil)
        observe(playerItem, index: index)
        armStallWatchdog(for: playerItem, index: index)
        ensureNext()
        refreshPlayback()
    }

    /// 把下一段排进队列预加载。只在有页面在看、且现在能播
    /// （仅 WiFi 没连 WiFi 时不偷偷费流量预加载）时才排。
    private func ensureNext() {
        guard WBAerial.canPlayNow,
              UIApplication.shared.applicationState != .background,
              let current = currentItemRef,
              player.currentItem === current else { return }
        let list = WBAerial.playlist
        guard list.count > 1 else { return }
        let ni = (loadedIndex + 1 + nextSkip) % list.count
        let nItem = list[ni]
        if let next = nextItemRef, nextIndex == ni, nextURL == nItem.url,
           player.items().contains(next) {
            return // 已经预加载对了，不重复排
        }
        if let stale = nextItemRef {
            removeObservers(id: ObjectIdentifier(stale))
            player.remove(stale)
            nextItemRef = nil
        }
        guard let url = URL(string: nItem.url) else { return }
        let playerItem = makeItem(url: url)
        guard player.canInsert(playerItem, after: current) else { return }
        nextItemRef = playerItem
        nextIndex = ni
        nextURL = nItem.url
        player.insert(playerItem, after: current)
        observe(playerItem, index: ni)
    }

    /// 队列已经切到预加载的那段了，把它认作当前段
    private func adoptNextAsCurrent() {
        guard let next = nextItemRef else { return }
        if let old = currentItemRef, old !== next {
            removeObservers(id: ObjectIdentifier(old))
        }
        currentItemRef = next
        loadedIndex = nextIndex
        loadedURL = nextURL
        WBAerial.currentIndex = loadedIndex
        nextItemRef = nil
        nextIndex = -1
        nextURL = ""
        nextSkip = 0
        failureCount = 0
        armStallWatchdog(for: next, index: loadedIndex)
    }

    private func observe(_ playerItem: AVPlayerItem, index idx: Int) {
        let id = ObjectIdentifier(playerItem)
        var tokens: [NSObjectProtocol] = []
        tokens.append(NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: playerItem,
            queue: .main) { [weak self] _ in
            self?.handleEnded(playerItem, index: idx)
        })
        tokens.append(NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: playerItem,
            queue: .main) { [weak self] _ in
            self?.handleItemFailure(playerItem, index: idx)
        })
        tokens.append(NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled, object: playerItem,
            queue: .main) { [weak self] _ in
            // 中途缓冲卡住：推一把接着播，别停在那一帧
            guard let self = self, playerItem === self.currentItemRef,
                  WBAerial.canPlayNow,
                  WBAppearance.bgKind == "aerial" else { return }
            self.player.play()
        })
        observers[id] = tokens
        statusObservations[id] = playerItem.observe(\.status, options: [.new]) {
            [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if item.status == .readyToPlay {
                    if item === self.currentItemRef {
                        self.failureCount = 0
                        self.stallWork?.cancel()
                        self.refreshPlayback()
                        WBAerial.notifyChanged()
                    }
                    // 下一段预加载 ready 了什么都不用做，播完队列自己接
                } else if item.status == .failed {
                    self.handleItemFailure(item, index: idx)
                }
            }
        }
    }

    private func removeObservers(id: ObjectIdentifier) {
        for token in observers[id] ?? [] {
            NotificationCenter.default.removeObserver(token)
        }
        observers[id] = nil
        statusObservations[id]?.invalidate()
        statusObservations[id] = nil
    }

    /// 当前段播完：队列里预加载好的下一段直接接上，丝滑切换
    private func handleEnded(_ playerItem: AVPlayerItem, index idx: Int) {
        guard playerItem === currentItemRef, idx == loadedIndex else { return }
        if let next = nextItemRef, player.items().contains(next) {
            if player.currentItem !== next {
                player.advanceToNextItem()
            }
            adoptNextAsCurrent()
            ensureNext()
            refreshPlayback()
            WBAerial.notifyChanged()
        } else {
            // 没预加载上（比如刚切回来），走老路换下一段
            WBAerial.advance(from: idx)
        }
    }

    private func handleItemFailure(_ playerItem: AVPlayerItem, index idx: Int) {
        if playerItem === nextItemRef {
            // 下一段预加载就失败了：悄悄换再下一段预加载，
            // 当前段照常播，不打扰
            removeObservers(id: ObjectIdentifier(playerItem))
            player.remove(playerItem)
            nextItemRef = nil
            nextIndex = -1
            nextURL = ""
            nextSkip += 1
            if nextSkip < WBAerial.playlist.count {
                ensureNext()
            }
            return
        }
        guard playerItem === currentItemRef, idx == loadedIndex else { return }
        // 当前段播不了就跳下一段；全都播不了就停，别死循环刷流量
        failureCount += 1
        guard failureCount < max(3, WBAerial.playlist.count) else {
            player.pause()
            WBAerial.notifyChanged()
            return
        }
        if let next = nextItemRef, player.items().contains(next) {
            player.advanceToNextItem()
            adoptNextAsCurrent()
            ensureNext()
            refreshPlayback()
            WBAerial.notifyChanged()
        } else {
            loadedURL = ""
            WBAerial.advance(from: idx)
        }
    }

    /// 卡住不报错也不出画面（文件没了/网拉不动）就别死等：
    /// 15 秒没 ready 自动跳下一段，轮播自己找能播的
    private func armStallWatchdog(for playerItem: AVPlayerItem, index idx: Int) {
        stallWork?.cancel()
        if playerItem.status == .readyToPlay { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, playerItem === self.currentItemRef,
                  self.loadedIndex == idx,
                  playerItem.status != .readyToPlay,
                  WBAerial.canPlayNow else { return }
            self.handleItemFailure(playerItem, index: idx)
        }
        stallWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    @objc func resumeIfNeeded() {
        refreshPlayback()
    }

    func refreshPlayback() {
        // 页面切换不停播（搜索/设置/私聊），退后台才停
        guard WBAppearance.bgKind == "aerial",
              UIApplication.shared.applicationState != .background else {
            player.pause()
            return
        }
        if WBAerial.canPlayNow {
            if player.currentItem == nil {
                loadCurrent()
            } else {
                // 回前台/解锁时如果当前段已经播完停住，直接切下一段，
                // 不要 play() 把同一段从头重播
                let duration = currentItemRef?.duration.seconds ?? 0
                let now = currentItemRef?.currentTime().seconds ?? 0
                if duration.isFinite, duration > 0, now >= duration - 0.05,
                   let item = currentItemRef {
                    handleEnded(item, index: loadedIndex)
                    return
                }
                ensureNext()
                player.play()
            }
        } else {
            player.pause()
        }
    }

    var isPlaying: Bool { player.rate > 0 }
}

// MARK: - 外观设置页（按老板确认的设计图）
// 从上到下：大预览（左上「预览」、气泡、右下背景类型）→ 最近使用 6 个
// → 画面来源四格 → 仅 WiFi / 当前航拍换一段 → 声音 → 片段 → 背景变暗
// → 填充方式 → 字体 → 字号 → 纯色背景。
// 原有功能全保留：在线链接、清除背景、单独声音、字体全选、片段循环、
// 最近缩略图点换长按删、原文件删了变灰提示重选。

final class WBAppearanceSettingsViewController: UIViewController,
    UIImagePickerControllerDelegate, UINavigationControllerDelegate,
    UIDocumentPickerDelegate, UITextFieldDelegate {

    private let previewBg = WBChatBackgroundView(forceMuted: true)
    private let previewOther = UITextView()
    private let previewMine = UITextView()
    private let previewKindPill = UILabel()
    private let bgStatus = UILabel()
    private let audioStatus = UILabel()
    private let onlineAudioField = UITextField()
    private let clipStartField = UITextField()
    private let clipEndField = UITextField()
    private let dimSlider = UISlider()
    private let soundSwitch = UISwitch()
    private let wifiSwitch = UISwitch()
    private let sizeSlider = UISlider()
    private let modeControl = UISegmentedControl(items: ["填充铺满", "完整适配", "原始大小"])
    private var pickKind = ""
    private let recentStack = UIStackView()
    private let recentEmpty = UILabel()
    private var lastBgSignature = ""
    private var sourceButtons: [UIButton] = []
    private let aerialCard = UIView()
    private let aerialNameLabel = UILabel()
    private let aerialSubLabel = UILabel()
    private let aerialThumb = UIImageView()
    private let fontValueLabel = UILabel()
    private var colorDots: [UIButton] = []
    private let solidColors: [(name: String, hex: String)] = [
        ("默认灰", "EDEDED"), ("米色", "E8DFCE"), ("浅蓝", "C7DCEA"),
        ("浅绿", "CBE3C8"), ("粉色", "F3CBD8"), ("黑色", "1C1C1E"),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "外观设置"
        view.backgroundColor = UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "完成", style: .done, target: self, action: #selector(doneTapped))

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.wbPin(to: view)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -28)
        ])

        stack.addArrangedSubview(makePreview())
        stack.addArrangedSubview(sectionHeader("最近使用", actionTitle: "管理",
                                              action: #selector(manageRecent)))
        stack.addArrangedSubview(makeRecentRow())
        stack.addArrangedSubview(noteLabel(
            "点缩略图换背景，长按删这一格。相册原文件删了的会变灰，点它提示重选。"))
        stack.addArrangedSubview(sectionHeader("画面来源"))
        stack.addArrangedSubview(makeSourceCard())
        stack.addArrangedSubview(makeBgStatusRow())
        stack.addArrangedSubview(makeAerialCard())
        stack.addArrangedSubview(sectionHeader("声音"))
        stack.addArrangedSubview(makeSoundCard())
        stack.addArrangedSubview(sectionHeader("片段"))
        stack.addArrangedSubview(makeClipCard())
        stack.addArrangedSubview(sectionHeader("背景变暗"))
        stack.addArrangedSubview(makeDimRow())
        stack.addArrangedSubview(sectionHeader("填充方式"))
        modeControl.heightAnchor.constraint(equalToConstant: 36).isActive = true
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        stack.addArrangedSubview(modeControl)
        stack.addArrangedSubview(sectionHeader("字体"))
        stack.addArrangedSubview(makeFontRow())
        stack.addArrangedSubview(sectionHeader("字号"))
        stack.addArrangedSubview(makeSizeRow())
        stack.addArrangedSubview(sectionHeader("纯色背景"))
        stack.addArrangedSubview(makeColorCard())

        NotificationCenter.default.addObserver(
            self, selector: #selector(appearanceChanged),
            name: .wbAppearanceChanged, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh),
            name: .wbAerialChanged, object: nil)
        WBAppearance.seedRecentIfNeeded()
        WBAerial.startMonitorIfNeeded()
        lastBgSignature = bgSignatureExcludingDim()
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        previewBg.setActive(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        previewBg.setActive(false)
    }

    @objc private func doneTapped() {
        view.endEditing(true)
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true, completion: nil)
        }
    }

    private func bgSignatureExcludingDim() -> String {
        [WBAppearance.bgKind, WBAppearance.bgPath, "\(WBAppearance.bgVersion)",
         WBAppearance.bgContentMode, "\(WBAppearance.bgMuted)",
         "\(WBAppearance.bgClipStart)", "\(WBAppearance.bgClipEnd)",
         WBAppearance.bgAudioPath].joined(separator: "|")
    }

    @objc private func appearanceChanged() {
        let sig = bgSignatureExcludingDim()
        if sig != lastBgSignature {
            lastBgSignature = sig
            previewBg.reload()
        }
        refresh()
    }

    // MARK: 通用小件

    private func sectionHeader(_ title: String, actionTitle: String? = nil,
                               action: Selector? = nil) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = UIFont.systemFont(ofSize: 13)
        label.textColor = .gray
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views: [UIView] = [label, spacer]
        if let actionTitle = actionTitle, let action = action {
            let b = UIButton(type: .system)
            b.setTitle(actionTitle, for: .normal)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 13)
            b.addTarget(self, action: action, for: .touchUpInside)
            views.append(b)
        }
        let row = UIStackView(arrangedSubviews: views)
        row.axis = .horizontal
        row.alignment = .center
        return row
    }

    private func makeCard() -> (UIView, UIStackView) {
        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 14
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return (card, stack)
    }

    private func makeButton(_ title: String, action: Selector,
                            destructive: Bool = false) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 15)
        b.setTitleColor(destructive ? WBColor.danger : WBColor.accent, for: .normal)
        b.backgroundColor = UIColor(red: 0.93, green: 0.96, blue: 0.94, alpha: 1)
        b.layer.cornerRadius = 9
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    private func buttonRow(_ buttons: [UIButton]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.spacing = 10
        row.distribution = .fillEqually
        return row
    }

    private func noteLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 12)
        label.textColor = .gray
        label.numberOfLines = 0
        return label
    }

    private func pillLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = .darkGray
        label.backgroundColor = UIColor.white.withAlphaComponent(0.88)
        label.layer.cornerRadius = 11
        label.layer.masksToBounds = true
        label.textAlignment = .center
        return label
    }

    // MARK: 顶部大预览

    private func makePreview() -> UIView {
        let box = UIView()
        box.layer.cornerRadius = 18
        box.layer.masksToBounds = true
        box.heightAnchor.constraint(equalToConstant: 232).isActive = true
        previewBg.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(previewBg)
        previewBg.wbPin(to: box)

        let previewPill = pillLabel("预览")
        previewPill.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(previewPill)
        NSLayoutConstraint.activate([
            previewPill.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            previewPill.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            previewPill.widthAnchor.constraint(equalToConstant: 52),
            previewPill.heightAnchor.constraint(equalToConstant: 24)
        ])

        let avatar = UIImageView(image: wbAvatarPlaceholder(name: "熊大", size: 72))
        avatar.layer.cornerRadius = 18
        avatar.clipsToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(avatar)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            avatar.topAnchor.constraint(equalTo: box.topAnchor, constant: 86),
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36)
        ])

        for (tv, text, mine) in [(previewOther, "冰岛海岸航拍太美了！", false),
                                 (previewMine, "是啊，周末一起去看现场吧。", true)] {
            tv.text = text
            tv.isEditable = false
            tv.isSelectable = false
            tv.isScrollEnabled = false
            tv.backgroundColor = mine ? WBColor.bubbleMine
                : UIColor.white.withAlphaComponent(0.95)
            tv.layer.cornerRadius = 12
            tv.textContainerInset = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
            tv.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(tv)
        }
        NSLayoutConstraint.activate([
            previewOther.topAnchor.constraint(equalTo: avatar.topAnchor),
            previewOther.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8),
            previewOther.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, multiplier: 0.66),
            previewMine.topAnchor.constraint(equalTo: previewOther.bottomAnchor, constant: 14),
            previewMine.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            previewMine.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, multiplier: 0.72)
        ])

        previewKindPill.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        previewKindPill.textColor = .darkGray
        previewKindPill.backgroundColor = UIColor.white.withAlphaComponent(0.88)
        previewKindPill.layer.cornerRadius = 11
        previewKindPill.layer.masksToBounds = true
        previewKindPill.textAlignment = .center
        previewKindPill.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(previewKindPill)
        NSLayoutConstraint.activate([
            previewKindPill.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
            previewKindPill.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
            previewKindPill.heightAnchor.constraint(equalToConstant: 24),
            previewKindPill.widthAnchor.constraint(greaterThanOrEqualToConstant: 86)
        ])
        return box
    }

    // MARK: 最近使用

    private func makeRecentRow() -> UIView {
        let wrap = UIView()
        recentEmpty.text = "还没用过背景，选一个图片/视频、在线链接或航拍后会出现在这里。"
        recentEmpty.font = UIFont.systemFont(ofSize: 13)
        recentEmpty.textColor = .gray
        recentEmpty.numberOfLines = 0
        recentEmpty.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(recentEmpty)
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(scroll)
        recentStack.axis = .horizontal
        recentStack.alignment = .center
        recentStack.spacing = 8
        recentStack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(recentStack)
        NSLayoutConstraint.activate([
            wrap.heightAnchor.constraint(equalToConstant: 68),
            recentEmpty.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 8),
            recentEmpty.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
            recentEmpty.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: wrap.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
            recentStack.topAnchor.constraint(equalTo: scroll.topAnchor),
            recentStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            recentStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            recentStack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            recentStack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
        ])
        return wrap
    }

    private func rebuildRecentThumbs() {
        for v in recentStack.arrangedSubviews {
            recentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let list = WBAppearance.recentBgs
        recentEmpty.isHidden = !list.isEmpty
        for (i, entry) in list.enumerated() {
            let b = UIButton(type: .custom)
            b.tag = i
            b.layer.cornerRadius = 10
            b.clipsToBounds = true
            b.backgroundColor = UIColor(white: 0.9, alpha: 1)
            b.widthAnchor.constraint(equalToConstant: 104).isActive = true
            b.heightAnchor.constraint(equalToConstant: 62).isActive = true
            if !entry.thumbPath.isEmpty,
               let img = UIImage(contentsOfFile: entry.thumbPath) {
                b.setBackgroundImage(img, for: .normal)
            }
            let missing = !WBAppearance.bgPathExists(entry.path)
            if missing {
                b.backgroundColor = UIColor(white: 0.75, alpha: 1)
                b.setBackgroundImage(nil, for: .normal)
                b.alpha = 0.55
                b.setTitle("已删", for: .normal)
                b.setTitleColor(.darkGray, for: .normal)
                b.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            } else if entry.kind == "video" || entry.kind == "aerial" {
                b.setTitle("▶", for: .normal)
                b.setTitleColor(.white, for: .normal)
                b.titleLabel?.font = UIFont.systemFont(ofSize: 20, weight: .bold)
                b.titleLabel?.layer.shadowColor = UIColor.black.cgColor
                b.titleLabel?.layer.shadowOpacity = 0.8
                b.titleLabel?.layer.shadowRadius = 3
                b.titleLabel?.layer.shadowOffset = .zero
            }
            if entry.path == WBAppearance.bgPath && entry.kind == WBAppearance.bgKind {
                b.layer.borderWidth = 3
                b.layer.borderColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1).cgColor
                let check = UILabel()
                check.text = "✓"
                check.font = UIFont.systemFont(ofSize: 12, weight: .bold)
                check.textColor = .white
                check.backgroundColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1)
                check.textAlignment = .center
                check.layer.cornerRadius = 9
                check.layer.masksToBounds = true
                check.translatesAutoresizingMaskIntoConstraints = false
                b.addSubview(check)
                NSLayoutConstraint.activate([
                    check.topAnchor.constraint(equalTo: b.topAnchor, constant: 4),
                    check.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -4),
                    check.widthAnchor.constraint(equalToConstant: 18),
                    check.heightAnchor.constraint(equalToConstant: 18)
                ])
            }
            b.addTarget(self, action: #selector(recentTapped(_:)), for: .touchUpInside)
            let lp = UILongPressGestureRecognizer(
                target: self, action: #selector(recentLongPressed(_:)))
            b.addGestureRecognizer(lp)
            recentStack.addArrangedSubview(b)
        }
    }

    @objc private func recentTapped(_ sender: UIButton) {
        let list = WBAppearance.recentBgs
        guard list.indices.contains(sender.tag) else { return }
        let entry = list[sender.tag]
        if !WBAppearance.bgPathExists(entry.path) {
            wbAlert("原文件已删",
                    "相册里的原\(entry.kind == "video" ? "视频" : "图片")删了，"
                    + "这个背景用不了了，请重新选一个背景。"
                    + "长按这个灰缩略图可以把这一格删掉。")
            return
        }
        WBAppearance.applyRecent(entry)
    }

    @objc private func recentLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let b = gesture.view as? UIButton else { return }
        let list = WBAppearance.recentBgs
        guard list.indices.contains(b.tag) else { return }
        WBAppearance.removeRecent(list[b.tag])
        wbToast("这一格背景删了")
    }

    @objc private func manageRecent() {
        let a = UIAlertController(
            title: "最近背景",
            message: "点缩略图换背景，长按删一格。最多留 6 个，新的进来最旧的自动删。",
            preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "清除全部最近背景", style: .destructive) { _ in
            WBAppearance.clearAllRecent()
            self.wbToast("最近背景全清了")
        })
        a.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = a.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width - 60, y: 120, width: 1, height: 1)
        }
        present(a, animated: true, completion: nil)
    }

    // MARK: 画面来源四格

    private func makeSourceCard() -> UIView {
        let (card, stack) = makeCard()
        let sources: [(icon: String, color: UIColor, title: String, sub: String, action: Selector)] = [
            ("photo.fill", UIColor(red: 0.15, green: 0.45, blue: 0.95, alpha: 1),
             "本地图片", "", #selector(pickImage)),
            ("video.fill", UIColor(red: 0.55, green: 0.35, blue: 0.90, alpha: 1),
             "本地视频", "", #selector(pickVideo)),
            ("link", UIColor(red: 0.15, green: 0.45, blue: 0.95, alpha: 1),
             "在线链接", "", #selector(applyOnlineBgPrompt)),
            ("globe", UIColor(red: 0.10, green: 0.60, blue: 0.45, alpha: 1),
             "航拍轮播", "Apple TV 航拍\n自动轮播", #selector(pickAerial)),
        ]
        var buttons: [UIButton] = []
        for (i, s) in sources.enumerated() {
            let b = UIButton(type: .custom)
            b.tag = i
            b.layer.cornerRadius = 12
            b.heightAnchor.constraint(equalToConstant: 108).isActive = true
            let iconBox = UIView()
            iconBox.backgroundColor = UIColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1)
            iconBox.layer.cornerRadius = 12
            iconBox.isUserInteractionEnabled = false
            iconBox.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(iconBox)
            let icon = UIImageView(image: UIImage(systemName: s.icon))
            icon.tintColor = s.color
            icon.contentMode = .scaleAspectFit
            icon.isUserInteractionEnabled = false
            icon.translatesAutoresizingMaskIntoConstraints = false
            iconBox.addSubview(icon)
            let title = UILabel()
            title.text = s.title
            title.font = UIFont.systemFont(ofSize: 14, weight: .medium)
            title.textAlignment = .center
            title.isUserInteractionEnabled = false
            title.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(title)
            let sub = UILabel()
            sub.text = s.sub
            sub.font = UIFont.systemFont(ofSize: 10)
            sub.textColor = .gray
            sub.textAlignment = .center
            sub.numberOfLines = 2
            sub.isUserInteractionEnabled = false
            sub.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(sub)
            NSLayoutConstraint.activate([
                iconBox.topAnchor.constraint(equalTo: b.topAnchor, constant: 10),
                iconBox.centerXAnchor.constraint(equalTo: b.centerXAnchor),
                iconBox.widthAnchor.constraint(equalToConstant: 48),
                iconBox.heightAnchor.constraint(equalToConstant: 48),
                icon.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 28),
                icon.heightAnchor.constraint(equalToConstant: 28),
                title.topAnchor.constraint(equalTo: iconBox.bottomAnchor, constant: 6),
                title.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 2),
                title.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -2),
                sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
                sub.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 2),
                sub.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -2),
            ])
            b.addTarget(self, action: s.action, for: .touchUpInside)
            sourceButtons.append(b)
            buttons.append(b)
        }
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        stack.addArrangedSubview(row)
        return card
    }

    private func makeBgStatusRow() -> UIView {
        bgStatus.font = UIFont.systemFont(ofSize: 13)
        bgStatus.textColor = .darkGray
        bgStatus.numberOfLines = 0
        let clear = UIButton(type: .system)
        clear.setTitle("清除背景", for: .normal)
        clear.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        clear.setTitleColor(WBColor.danger, for: .normal)
        clear.addTarget(self, action: #selector(clearBg), for: .touchUpInside)
        clear.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [bgStatus, clear])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        return row
    }

    // MARK: 航拍专属卡（仅 WiFi + 当前航拍换一段）

    private func makeAerialCard() -> UIView {
        aerialCard.backgroundColor = .white
        aerialCard.layer.cornerRadius = 14
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        aerialCard.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: aerialCard.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: aerialCard.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: aerialCard.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: aerialCard.bottomAnchor, constant: -14)
        ])
        let wifiTitle = UILabel()
        wifiTitle.text = "仅WiFi播放航拍"
        wifiTitle.font = UIFont.systemFont(ofSize: 15)
        wifiSwitch.onTintColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1)
        wifiSwitch.addTarget(self, action: #selector(wifiToggled), for: .valueChanged)
        let spacer1 = UIView()
        spacer1.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let wifiRow = UIStackView(arrangedSubviews: [wifiTitle, spacer1, wifiSwitch])
        wifiRow.axis = .horizontal
        wifiRow.alignment = .center
        stack.addArrangedSubview(wifiRow)

        let divider = UIView()
        divider.backgroundColor = UIColor(white: 0.92, alpha: 1)
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        stack.addArrangedSubview(divider)

        let currentTitle = UILabel()
        currentTitle.text = "当前航拍"
        currentTitle.font = UIFont.systemFont(ofSize: 15)
        aerialThumb.layer.cornerRadius = 8
        aerialThumb.clipsToBounds = true
        aerialThumb.contentMode = .scaleAspectFill
        aerialThumb.backgroundColor = UIColor(red: 0.15, green: 0.45, blue: 0.70, alpha: 1)
        aerialThumb.widthAnchor.constraint(equalToConstant: 56).isActive = true
        aerialThumb.heightAnchor.constraint(equalToConstant: 40).isActive = true
        aerialNameLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        aerialNameLabel.numberOfLines = 1
        aerialSubLabel.text = "Apple TV 航拍"
        aerialSubLabel.font = UIFont.systemFont(ofSize: 12)
        aerialSubLabel.textColor = .gray
        let nameStack = UIStackView(arrangedSubviews: [aerialNameLabel, aerialSubLabel])
        nameStack.axis = .vertical
        nameStack.spacing = 2
        let next = UIButton(type: .system)
        next.setTitle("换一段", for: .normal)
        next.titleLabel?.font = UIFont.systemFont(ofSize: 14)
        next.backgroundColor = UIColor(red: 0.93, green: 0.94, blue: 0.97, alpha: 1)
        next.layer.cornerRadius = 9
        next.widthAnchor.constraint(equalToConstant: 72).isActive = true
        next.heightAnchor.constraint(equalToConstant: 36).isActive = true
        next.addTarget(self, action: #selector(nextAerial), for: .touchUpInside)
        let spacer2 = UIView()
        spacer2.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let currentRow = UIStackView(arrangedSubviews:
            [currentTitle, aerialThumb, nameStack, spacer2, next])
        currentRow.axis = .horizontal
        currentRow.spacing = 10
        currentRow.alignment = .center
        stack.addArrangedSubview(currentRow)
        return aerialCard
    }

    @objc private func wifiToggled() {
        WBAerial.wifiOnly = wifiSwitch.isOn
        wbToast(wifiSwitch.isOn ? "航拍只在 WiFi 下播" : "航拍流量下也播")
        refresh()
    }

    @objc private func nextAerial() {
        WBAerial.advance()
        refresh()
    }

    @objc private func pickAerial() {
        WBAppearance.setAerialBackground()
        wbToast(WBAerial.canPlayNow ? "航拍轮播设好了" : "航拍设好了，连上 WiFi 自动播")
        refresh()
    }

    // MARK: 声音

    private func makeSoundCard() -> UIView {
        let (card, stack) = makeCard()
        let title = UILabel()
        title.text = "声音"
        title.font = UIFont.systemFont(ofSize: 15)
        soundSwitch.onTintColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1)
        soundSwitch.addTarget(self, action: #selector(soundToggled), for: .valueChanged)
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let switchRow = UIStackView(arrangedSubviews: [title, spacer, soundSwitch])
        switchRow.axis = .horizontal
        switchRow.alignment = .center
        stack.addArrangedSubview(switchRow)

        audioStatus.font = UIFont.systemFont(ofSize: 13)
        audioStatus.textColor = .darkGray
        audioStatus.numberOfLines = 0
        stack.addArrangedSubview(audioStatus)
        stack.addArrangedSubview(buttonRow([
            makeButton("本地选声音", action: #selector(pickAudio)),
            makeButton("清除单独声音", action: #selector(clearAudio), destructive: true)
        ]))
        onlineAudioField.placeholder = "在线声音链接 https://…"
        onlineAudioField.font = UIFont.systemFont(ofSize: 14)
        onlineAudioField.keyboardType = .URL
        onlineAudioField.autocapitalizationType = .none
        onlineAudioField.autocorrectionType = .no
        onlineAudioField.borderStyle = .roundedRect
        onlineAudioField.delegate = self
        onlineAudioField.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let applyAudio = makeButton("应用", action: #selector(applyOnlineAudio))
        applyAudio.widthAnchor.constraint(equalToConstant: 76).isActive = true
        let audioRow = UIStackView(arrangedSubviews: [onlineAudioField, applyAudio])
        audioRow.axis = .horizontal
        audioRow.spacing = 10
        stack.addArrangedSubview(audioRow)
        stack.addArrangedSubview(noteLabel(
            "画面和声音分开选、自由组合：航拍没声音，单独声音该播还播；"
            + "不选单独声音时，声音跟背景视频走。"))
        return card
    }

    @objc private func soundToggled() {
        WBAppearance.bgMuted = !soundSwitch.isOn
        wbToast(soundSwitch.isOn ? "背景声音开了" : "背景静音了")
    }

    @objc private func pickAudio() {
        let picker = UIDocumentPickerViewController(
            documentTypes: ["public.audio", "public.movie"], in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    @objc private func clearAudio() {
        WBAppearance.clearSeparateAudio()
        wbToast("单独背景声音清除了")
    }

    @objc private func applyOnlineAudio() {
        let text = (onlineAudioField.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { wbToast("先粘贴在线声音链接"); return }
        view.endEditing(true)
        audioStatus.text = "正在下载背景声音…"
        WBAppearance.setOnlineAudio(urlString: text) { [weak self] _, msg in
            self?.refresh()
            self?.wbToast(msg)
        }
    }

    // MARK: 片段

    private func makeClipCard() -> UIView {
        let (card, stack) = makeCard()
        let startTitle = UILabel()
        startTitle.text = "开始"
        startTitle.font = UIFont.systemFont(ofSize: 15)
        let endTitle = UILabel()
        endTitle.text = "结束"
        endTitle.font = UIFont.systemFont(ofSize: 15)
        for (field, placeholder) in [(clipStartField, "00:00"),
                                     (clipEndField, "00:00，0=整段")] {
            field.placeholder = placeholder
            field.font = UIFont.systemFont(ofSize: 15)
            field.textAlignment = .center
            field.keyboardType = .numbersAndPunctuation
            field.backgroundColor = UIColor(red: 0.94, green: 0.94, blue: 0.96, alpha: 1)
            field.layer.cornerRadius = 9
            field.delegate = self
            field.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        clipStartField.text = WBAppearance.bgClipStart > 0
            ? formatClip(WBAppearance.bgClipStart) : ""
        clipEndField.text = WBAppearance.bgClipEnd > 0
            ? formatClip(WBAppearance.bgClipEnd) : ""
        let dash = UILabel()
        dash.text = "—"
        dash.textColor = .gray
        let row = UIStackView(arrangedSubviews:
            [startTitle, clipStartField, dash, endTitle, clipEndField])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        stack.addArrangedSubview(row)
        // 等宽约束等输入框进了层级再激活，没进层级激活会闪退
        clipStartField.widthAnchor.constraint(equalTo: clipEndField.widthAnchor).isActive = true
        stack.addArrangedSubview(noteLabel(
            "仅对本地/在线视频生效，航拍整段播完自动换下一段。填秒数或分:秒都行。"))
        stack.addArrangedSubview(buttonRow([
            makeButton("只循环这一段", action: #selector(applyClip)),
            makeButton("整段循环", action: #selector(clearClip))
        ]))
        return card
    }

    private func formatClip(_ v: Double) -> String {
        let total = Int(v.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func parseClip(_ text: String?) -> Double {
        let t = (text ?? "").trimmingCharacters(in: .whitespaces)
        if t.contains(":") {
            let parts = t.split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
            return 0
        }
        return Double(t) ?? 0
    }

    @objc private func applyClip() {
        view.endEditing(true)
        let start = parseClip(clipStartField.text)
        let end = parseClip(clipEndField.text)
        if end > 0 && end <= start {
            wbAlert("起止不对", "结束要比开始大，结束填 0 就是整段循环。")
            return
        }
        WBAppearance.bgClipStart = max(0, start)
        WBAppearance.bgClipEnd = max(0, end)
        wbToast(end > 0 ? "背景只循环 \(formatClip(start)) 到 \(formatClip(end))"
                        : "背景整段循环")
    }

    @objc private func clearClip() {
        view.endEditing(true)
        clipStartField.text = ""
        clipEndField.text = ""
        WBAppearance.bgClipStart = 0
        WBAppearance.bgClipEnd = 0
        wbToast("背景整段循环")
    }

    // MARK: 变暗 / 填充 / 字体 / 字号 / 纯色

    private func makeDimRow() -> UIView {
        let sun = UIImageView(image: UIImage(systemName: "sun.min.fill"))
        sun.tintColor = .gray
        let moon = UIImageView(image: UIImage(systemName: "moon.fill"))
        moon.tintColor = .gray
        dimSlider.minimumValue = 0
        dimSlider.maximumValue = 0.8
        dimSlider.value = Float(WBAppearance.bgDim)
        dimSlider.addTarget(self, action: #selector(dimChanging), for: .valueChanged)
        dimSlider.addTarget(self, action: #selector(dimCommitted),
                            for: [.touchUpInside, .touchUpOutside])
        let row = UIStackView(arrangedSubviews: [sun, dimSlider, moon])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        return row
    }

    @objc private func dimChanging() {
        previewBg.applyDim(CGFloat(dimSlider.value))
    }

    @objc private func dimCommitted() {
        WBAppearance.bgDim = CGFloat(dimSlider.value)
    }

    @objc private func modeChanged() {
        let modes = ["fill", "fit", "original"]
        guard modes.indices.contains(modeControl.selectedSegmentIndex) else { return }
        WBAppearance.bgContentMode = modes[modeControl.selectedSegmentIndex]
    }

    private func makeFontRow() -> UIView {
        let (card, stack) = makeCard()
        let title = UILabel()
        title.text = "字体"
        title.font = UIFont.systemFont(ofSize: 15)
        fontValueLabel.font = UIFont.systemFont(ofSize: 15)
        fontValueLabel.textColor = .gray
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = .lightGray
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [title, spacer, fontValueLabel, chevron])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        stack.addArrangedSubview(row)
        let tap = UITapGestureRecognizer(target: self, action: #selector(pickFont))
        card.addGestureRecognizer(tap)
        return card
    }

    @objc private func pickFont() {
        let a = UIAlertController(title: "选字体", message: nil,
                                  preferredStyle: .actionSheet)
        for choice in WBAppearance.fontChoices {
            let selected = choice.name == WBAppearance.fontName
            a.addAction(UIAlertAction(
                title: (selected ? "✓ " : "") + choice.label, style: .default) { _ in
                WBAppearance.fontName = choice.name
            })
        }
        a.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = a.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.width / 2,
                                    y: view.bounds.height - 120, width: 1, height: 1)
        }
        present(a, animated: true, completion: nil)
    }

    private func makeSizeRow() -> UIView {
        let small = UILabel()
        small.text = "A"
        small.font = UIFont.systemFont(ofSize: 13)
        small.textColor = .gray
        let big = UILabel()
        big.text = "A"
        big.font = UIFont.systemFont(ofSize: 22)
        big.textColor = .gray
        sizeSlider.minimumValue = 14
        sizeSlider.maximumValue = 22
        sizeSlider.value = Float(WBAppearance.fontSize)
        sizeSlider.addTarget(self, action: #selector(sizeChanging), for: .valueChanged)
        sizeSlider.addTarget(self, action: #selector(sizeCommitted),
                             for: [.touchUpInside, .touchUpOutside])
        let row = UIStackView(arrangedSubviews: [small, sizeSlider, big])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        return row
    }

    @objc private func sizeChanging() {
        let size = CGFloat(sizeSlider.value.rounded())
        previewOther.font = WBAppearance.font(size: size)
        previewMine.font = WBAppearance.font(size: size)
    }

    @objc private func sizeCommitted() {
        WBAppearance.fontSize = CGFloat(sizeSlider.value.rounded())
    }

    private func makeColorCard() -> UIView {
        let (card, stack) = makeCard()
        let title = UILabel()
        title.text = "纯色背景"
        title.font = UIFont.systemFont(ofSize: 15)
        var views: [UIView] = [title]
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        views.append(spacer)
        for (i, c) in solidColors.enumerated() {
            let dot = UIButton(type: .custom)
            dot.tag = i
            dot.backgroundColor = WBAppearance.colorFromHex(c.hex)
            dot.layer.cornerRadius = 15
            dot.layer.borderWidth = 1
            dot.layer.borderColor = UIColor(white: 0.85, alpha: 1).cgColor
            dot.widthAnchor.constraint(equalToConstant: 30).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 30).isActive = true
            dot.addTarget(self, action: #selector(colorTapped(_:)), for: .touchUpInside)
            colorDots.append(dot)
            views.append(dot)
        }
        let row = UIStackView(arrangedSubviews: views)
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        stack.addArrangedSubview(row)
        return card
    }

    @objc private func colorTapped(_ sender: UIButton) {
        guard solidColors.indices.contains(sender.tag) else { return }
        let c = solidColors[sender.tag]
        WBAppearance.setColorBackground(hex: c.hex, name: c.name)
        wbToast("纯色背景：\(c.name)")
        refresh()
    }

    // MARK: 画面来源动作

    @objc private func pickImage() { pickBackground(kind: "image") }
    @objc private func pickVideo() { pickBackground(kind: "video") }

    private func pickBackground(kind: String) {
        pickKind = kind
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = kind == "video" ? ["public.movie"] : ["public.image"]
        picker.videoQuality = .typeHigh
        picker.videoExportPreset = AVAssetExportPresetPassthrough
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    @objc private func clearBg() {
        WBAppearance.clearBackground()
        wbToast("背景清除了")
        refresh()
    }

    @objc private func applyOnlineBgPrompt() {
        let a = UIAlertController(
            title: "在线链接背景",
            message: "粘贴图片/视频链接，要以 .mp4/.mov 或 .jpg/.png 结尾，下载缓存进 App。",
            preferredStyle: .alert)
        a.addTextField { field in
            field.placeholder = "https://…"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        a.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        a.addAction(UIAlertAction(title: "应用", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let text = (a.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { self.wbToast("先粘贴在线链接"); return }
            self.bgStatus.text = "正在下载背景…"
            WBAppearance.setOnlineBackground(urlString: text) { [weak self] _, msg in
                self?.refresh()
                self?.wbToast(msg)
            }
        })
        present(a, animated: true, completion: nil)
    }

    // MARK: 刷新显示

    @objc private func refresh() {
        rebuildRecentThumbs()
        let kind = WBAppearance.bgKind
        switch kind {
        case "aerial":
            let name = WBAerial.current?.name ?? ""
            bgStatus.text = "现在：航拍轮播（\(name)）"
                + (WBAerial.statusText.isEmpty ? "" : "。\(WBAerial.statusText)")
            previewKindPill.text = "▶ 航拍视频"
        case "color":
            bgStatus.text = "现在：纯色背景（\(WBAppearance.bgSource)）"
            previewKindPill.text = "纯色背景"
        case "video", "image":
            if WBAppearance.hasBackground {
                bgStatus.text = "现在：\(kind == "video" ? "视频" : "图片")背景（\(WBAppearance.bgSource)）"
            } else {
                bgStatus.text = "现在：原文件已删，背景用不了了，请重新选一个"
            }
            previewKindPill.text = kind == "video" ? "▶ 视频背景" : "图片背景"
        default:
            bgStatus.text = "现在：没设背景"
            previewKindPill.text = "没设背景"
        }
        // 画面来源选中框
        let selectedSource: Int
        if kind == "aerial" {
            selectedSource = 3
        } else if WBAppearance.bgSource.hasPrefix("http") {
            selectedSource = 2
        } else if kind == "video" {
            selectedSource = 1
        } else if kind == "image" {
            selectedSource = 0
        } else {
            selectedSource = -1
        }
        for (i, b) in sourceButtons.enumerated() {
            let selected = i == selectedSource
            b.layer.borderWidth = selected ? 2.5 : 0
            b.layer.borderColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1).cgColor
            // 选中打勾
            b.subviews.filter { $0.tag == 999 }.forEach { $0.removeFromSuperview() }
            if selected {
                let check = UILabel()
                check.tag = 999
                check.text = "✓"
                check.font = UIFont.systemFont(ofSize: 12, weight: .bold)
                check.textColor = .white
                check.backgroundColor = UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1)
                check.textAlignment = .center
                check.layer.cornerRadius = 10
                check.layer.masksToBounds = true
                check.isUserInteractionEnabled = false
                check.translatesAutoresizingMaskIntoConstraints = false
                b.addSubview(check)
                NSLayoutConstraint.activate([
                    check.topAnchor.constraint(equalTo: b.topAnchor, constant: 4),
                    check.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -4),
                    check.widthAnchor.constraint(equalToConstant: 20),
                    check.heightAnchor.constraint(equalToConstant: 20)
                ])
            }
        }
        aerialCard.isHidden = kind != "aerial"
        wifiSwitch.isOn = WBAerial.wifiOnly
        aerialNameLabel.text = WBAerial.current?.name ?? "航拍"
        aerialSubLabel.text = "Apple TV 航拍 · 第 \(WBAerial.currentIndex + 1)/\(WBAerial.playlist.count) 段"
        if let entry = WBAppearance.recentBgs.first(where: { $0.kind == "aerial" }),
           !entry.thumbPath.isEmpty {
            aerialThumb.image = UIImage(contentsOfFile: entry.thumbPath)
        }
        if WBAppearance.hasSeparateAudio {
            audioStatus.text = "现在：单独声音（\(WBAppearance.bgAudioSource)），画面静音、播这个声音"
        } else if kind == "video" && WBAppearance.hasBackground {
            audioStatus.text = "现在：没单独选声音，声音跟背景视频走"
        } else {
            audioStatus.text = "现在：没单独选声音"
        }
        soundSwitch.isOn = !WBAppearance.bgMuted
        modeControl.selectedSegmentIndex = ["fill", "fit", "original"]
            .firstIndex(of: WBAppearance.bgContentMode) ?? 0
        if !dimSlider.isTracking { dimSlider.value = Float(WBAppearance.bgDim) }
        if !sizeSlider.isTracking { sizeSlider.value = Float(WBAppearance.fontSize) }
        previewOther.font = WBAppearance.font(size: WBAppearance.fontSize)
        previewMine.font = WBAppearance.font(size: WBAppearance.fontSize)
        fontValueLabel.text = WBAppearance.fontChoices
            .first(where: { $0.name == WBAppearance.fontName })?.label ?? "系统默认"
        if WBAppearance.fontName.isEmpty { fontValueLabel.text = "系统默认" }
        for (i, dot) in colorDots.enumerated() {
            let selected = kind == "color"
                && WBAppearance.bgPath == solidColors[i].hex
            dot.setTitle(selected ? "✓" : "", for: .normal)
            dot.setTitleColor(solidColors[i].hex == "1C1C1E" ? .white : WBColor.accent,
                              for: .normal)
            dot.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            dot.layer.borderWidth = selected ? 2.5 : 1
            dot.layer.borderColor = (selected
                ? UIColor(red: 0.16, green: 0.75, blue: 0.35, alpha: 1)
                : UIColor(white: 0.85, alpha: 1)).cgColor
        }
    }

    // MARK: 选文件回调

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        let kind = pickKind
        pickKind = ""
        if let asset = info[.phAsset] as? PHAsset {
            WBAppearance.setAlbumBackground(
                identifier: asset.localIdentifier,
                kind: asset.mediaType == .video ? "video" : "image")
            refresh()
            wbToast(asset.mediaType == .video ? "视频背景设好了（相册原文件，不压缩）"
                                               : "图片背景设好了（相册原文件，不压缩）")
        } else if kind == "video", let url = info[.mediaURL] as? URL {
            bgStatus.text = "正在设视频背景…"
            WBAppearance.setLocalBackground(from: url, kind: "video") { [weak self] ok in
                self?.refresh()
                self?.wbToast(ok ? "视频背景设好了" : "视频背景没设成，换一个试试")
            }
        } else if let image = info[.originalImage] as? UIImage {
            WBAppearance.setLocalImage(image) { [weak self] ok in
                self?.refresh()
                self?.wbToast(ok ? "图片背景设好了" : "图片背景没设成")
            }
        } else {
            wbToast("没选到，背景没改")
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        pickKind = ""
        picker.dismiss(animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        audioStatus.text = "正在设背景声音…"
        WBAppearance.setLocalAudio(from: url) { [weak self] ok in
            self?.refresh()
            self?.wbToast(ok ? "背景声音设好了，和画面分开播" : "背景声音没设成，换一个文件试试")
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

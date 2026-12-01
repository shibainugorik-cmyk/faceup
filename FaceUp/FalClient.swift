import UIKit
import Security

struct FaceUpError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Запрос к нейросети на fal.ai
enum FalClient {
    static func edit(image: UIImage, prompt: String, model: AIModel, resolution: String, apiKey: String) async throws -> UIImage {
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else {
            throw FaceUpError(message: "Не удалось подготовить фото")
        }
        var body: [String: Any] = [
            "prompt": prompt,
            "image_urls": ["data:image/jpeg;base64," + jpeg.base64EncodedString()],
            "num_images": 1,
            "output_format": "jpeg",
            "sync_mode": true
        ]
        if model.supportsResolution { body["resolution"] = resolution }

        guard let url = URL(string: "https://fal.run/" + model.rawValue) else {
            throw FaceUpError(message: "Неверный адрес модели")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("Key " + apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FaceUpError(message: "Нет связи с fal.ai. Проверь интернет и попробуй ещё раз.")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw FaceUpError(message: errorText(code: code, data: data)) }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [[String: Any]],
              let link = images.first?["url"] as? String else {
            let text = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw FaceUpError(message: "Нейросеть не вернула фото. \(text)")
        }

        let imageData: Data
        if link.hasPrefix("data:"), let comma = link.firstIndex(of: ","),
           let decoded = Data(base64Encoded: String(link[link.index(after: comma)...])) {
            imageData = decoded
        } else if let remote = URL(string: link) {
            imageData = try await URLSession.shared.data(from: remote).0
        } else {
            throw FaceUpError(message: "Не удалось получить результат")
        }
        guard let result = UIImage(data: imageData) else {
            throw FaceUpError(message: "Не удалось открыть результат")
        }
        return result.normalized(maxDimension: 4096)
    }

    private static func errorText(code: Int, data: Data) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        let lower = raw.lowercased()
        if code == 401 || code == 403 {
            if lower.contains("balance") || lower.contains("exhausted") || lower.contains("locked") {
                return "На балансе fal.ai закончились деньги. Пополни его на fal.ai → Billing."
            }
            return "Ключ fal.ai не подходит. Проверь его в настройках (⚙︎)."
        }
        if lower.contains("balance") || lower.contains("exhausted") || code == 402 {
            return "На балансе fal.ai закончились деньги. Пополни его на fal.ai → Billing."
        }
        if code == 422 {
            return "Нейросеть отклонила запрос: \(raw.prefix(250))"
        }
        return "Ошибка \(code): \(raw.prefix(250))"
    }
}

/// Хранение ключа в связке ключей iPhone
enum KeyStore {
    private static let service = "FaceUp.falKey"

    static func load() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let key = String(data: data, encoding: .utf8) else { return "" }
        return key
    }

    static func save(_ key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

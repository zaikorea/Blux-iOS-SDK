//
//  DeviceService.swift
//  BluxClient
//
//  Created by Tommy on 5/21/24.
//

import Foundation
import UIKit

enum DeviceService {
    /// Get system information from device
    static func getBluxDeviceInfo() -> BluxDeviceInfo {
        // Select the preferred language to avoid errors when the device language and languageCode are different
        let languageCode =
            Locale.preferredLanguages.count > 0
                ? Locale(identifier: Locale.preferredLanguages.first!).languageCode
                : nil

        return BluxDeviceInfo(
            platform: "ios",
            deviceModel: UIDevice.current.model,
            osVersion: UIDevice.current.systemVersion,
            sdkVersion: SdkConfig.sdkVersion,
            timezone: TimeZone.current.identifier,
            languageCode: languageCode,
            countryCode: Locale.current.regionCode,
            sdkType: SdkConfig.sdkType.rawValue,
            sessionId: SdkConfig.sessionId,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        )
    }

    @available(iOSApplicationExtension, unavailable)
    static func initializeDevice(
        deviceId: String?,
        customDeviceId: String? = nil,
        completion: @escaping (Result<BluxDeviceResponse, Error>) -> Void = { _ in }
    ) {
        let body = getBluxDeviceInfo()
        body.deviceId = deviceId
        let trimmedCustomDeviceId = customDeviceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        body.customDeviceId = (trimmedCustomDeviceId?.isEmpty == false) ? trimmedCustomDeviceId : nil

        guard let clientId = SdkConfig.clientIdInUserDefaults else {
            completion(.failure(NSError(domain: "DeviceService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Client ID not found"])))
            return
        }

        HTTPClient.shared.post(
            path: "/applications/" + clientId + "/blux-users/initialize",
            body: body
        ) { (response: BluxDeviceResponse?, error) in
            if let error = error {
                Logger.error("Failed to request create device. - \(error)")
                completion(.failure(error))
                return
            }

            if let bluxDeviceResponse = response {
                replaceBluxId(bluxDeviceResponse.bluxId)
                SdkConfig.deviceIdInUserDefaults = bluxDeviceResponse.deviceId
                SdkConfig.userIdInUserDefaults = nil

                Logger.verbose("Create device request success.")
                Logger.verbose("Blux ID: \(bluxDeviceResponse.bluxId).")
                Logger.verbose(
                    "Device ID: \(String(describing: bluxDeviceResponse.deviceId))."
                )
                completion(.success(bluxDeviceResponse))
            } else {
                completion(.failure(NSError(domain: "DeviceService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unexpected response"])))
            }
        }
    }

    @available(iOSApplicationExtension, unavailable)
    static func replaceBluxId(_ bluxId: String) {
        let previousId = SdkConfig.bluxIdInUserDefaults
        SdkConfig.bluxIdInUserDefaults = bluxId
        if let previousId = previousId, previousId != bluxId {
            InappService.notifyPageTransition()
        }
    }

    /// 디바이스의 푸시 토큰을 갱신한다. 요청은 initialize 응답 뒤에 보낸다.
    ///
    /// 토큰은 유저가 아니라 디바이스의 것이라 credential이 바뀌어 대기 중인 요청을 비워도 남기고,
    /// bluxId는 보낼 때 읽어 initialize·signIn·signOut이 바꾼 유저로 보낸다.
    /// - Parameter pushToken: APNs 토큰. 알림 권한이 없으면 nil을 보내 서버의 토큰을 지운다.
    static func updatePushToken(
        _ pushToken: String?,
        completion: @escaping (Result<BluxDeviceResponse, Error>) -> Void = { _ in }
    ) {
        EventQueue.shared.addEvent(survivesCredentialChange: true) { done in
            guard let clientId = SdkConfig.clientIdInUserDefaults,
                  let bluxId = SdkConfig.bluxIdInUserDefaults,
                  let deviceId = SdkConfig.deviceIdInUserDefaults
            else {
                completion(.failure(NSError(domain: "DeviceService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Required IDs not found"])))
                done()
                return
            }

            let body = getBluxDeviceInfo()
            body.pushToken = pushToken

            HTTPClient.shared.put(
                path: "/applications/" + clientId + "/blux-users/" + bluxId
                    + "/devices/" + deviceId,
                body: body
            ) { (response: BluxDeviceResponse?, error) in
                defer { done() }

                if let error = error {
                    Logger.error("Failed to update device. - \(error)")
                    completion(.failure(error))
                    return
                }

                if let bluxDeviceResponse = response {
                    Logger.verbose("Update device request success.")
                    Logger.verbose("Blux ID: \(bluxDeviceResponse.bluxId).")
                    completion(.success(bluxDeviceResponse))
                } else {
                    completion(.failure(NSError(domain: "DeviceService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unexpected response"])))
                }
            }
        }
    }
}

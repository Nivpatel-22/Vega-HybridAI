//
//  AuthManager.swift
//  Vega
//
//  Created by Niv Patel on 24/11/26.
//

import Foundation
import Combine
import UIKit
import FirebaseCore
import FirebaseAuth
import GoogleSignIn

@MainActor
final class AuthManager: ObservableObject {
    @Published var user: User?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var verificationID: String?

    nonisolated(unsafe) private var authStateHandle: AuthStateDidChangeListenerHandle?

    init() {
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in
                self?.user = Auth.auth().currentUser
            }
        }
    }

    deinit {
        if let handle = authStateHandle {
            Auth.auth().removeStateDidChangeListener(handle)
        }
    }

    func signInWithGoogle() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Missing Firebase Client ID."
            return
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)

        guard let rootViewController = topViewController() else {
            errorMessage = "Unable to find active screen."
            return
        }

        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootViewController)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Missing Google ID token."
                return
            }

            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: result.user.accessToken.tokenString
            )
            try await Auth.auth().signIn(with: credential)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendOTP(to phoneNumber: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let cleaned = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.hasPrefix("+"), cleaned.count >= 10 else {
            errorMessage = "Include your country code (e.g. +919876543210)."
            return
        }

        do {
            let id = try await PhoneAuthProvider.provider().verifyPhoneNumber(cleaned, uiDelegate: nil)
            verificationID = id
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func verifyOTP(_ code: String) async {
        guard let verificationID else {
            errorMessage = "Request an OTP code first."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let credential = PhoneAuthProvider.provider().credential(
                withVerificationID: verificationID,
                verificationCode: code.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            try await Auth.auth().signIn(with: credential)
            self.verificationID = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signOut() {
        do {
            try Auth.auth().signOut()
            GIDSignIn.sharedInstance.signOut()
            verificationID = nil
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func topViewController() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: { $0.isKeyWindow })?
            .rootViewController
    }
}

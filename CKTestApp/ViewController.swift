//
//  ViewController.swift
//  CKTestApp
//
//  Purpose: demo screen - two entries that open the browser on the app sandbox and on
//  the App Group container, and the FTP panel reachable from the browser toolbar.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

import UIKit
import ContainerKit

class ViewController: UIViewController {
    // Replace with an App Group your own team owns before signing this test app.
    private let appGroupIdentifier = "group.com.example.ck.Demo"

    override func viewDidLoad() {
        super.viewDidLoad()
        setupRootMenu()
    }

    private func setupRootMenu() {
        view.backgroundColor = UIColor(red: 1, green: 0.5781051517, blue: 0, alpha: 1)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "ContainerBrowser"
        titleLabel.textColor = .black
        titleLabel.font = .boldSystemFont(ofSize: 28)
        titleLabel.textAlignment = .center

        let versionLabel = UILabel()
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        versionLabel.text = CKInfo.versionText()
        versionLabel.textColor = .black
        versionLabel.font = .boldSystemFont(ofSize: 14)
        versionLabel.textAlignment = .center
        versionLabel.adjustsFontSizeToFitWidth = true
        versionLabel.minimumScaleFactor = 0.75

        let stackView = UIStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.spacing = 18
        stackView.alignment = .fill
        stackView.distribution = .fillEqually

        let documentButton = entryButton(title: "App Document Root", action: #selector(openDocumentRoot))
        let appGroupButton = entryButton(title: "App Group Sandbox Root", action: #selector(openAppGroupRoot))

        stackView.addArrangedSubview(documentButton)
        stackView.addArrangedSubview(appGroupButton)

        view.addSubview(titleLabel)
        view.addSubview(versionLabel)
        view.addSubview(stackView)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -24),
            titleLabel.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 70),

            versionLabel.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 24),
            versionLabel.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -24),
            versionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            versionLabel.heightAnchor.constraint(equalToConstant: 22),

            stackView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 28),
            stackView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -28),
            stackView.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 48),
            documentButton.heightAnchor.constraint(equalToConstant: 56)
        ])
    }

    private func entryButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(title, for: .normal)
        button.setTitleColor(.systemGreen, for: .normal)
        button.backgroundColor = .black
        button.titleLabel?.font = .boldSystemFont(ofSize: 18)
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 2
        button.layer.borderColor = UIColor.black.cgColor
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func openDocumentRoot() {
        openBrowser(isAppSpace: true)
    }

    @objc private func openAppGroupRoot() {
        openBrowser(isAppSpace: false)
    }

    private func openBrowser(isAppSpace: Bool) {
        let ck = ContainerBrowser()
        ck.modalPresentationStyle = .fullScreen
        ck.isAppSpace = isAppSpace
        if !isAppSpace {
            ck.appGroupIdentifier = appGroupIdentifier
        }

        let nav = UINavigationController(rootViewController: ck)
        nav.modalPresentationStyle = .fullScreen
        nav.navigationBar.isTranslucent = false
        present(nav, animated: true)
    }
}

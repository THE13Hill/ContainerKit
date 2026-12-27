//
//  CKSimpleReadingVC.swift
//  ContainerKit
//
//  Purpose: text viewer - read-only, with keyword highlighting and a filter that keeps
//  only the lines containing that keyword.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

import UIKit

private let ckStaticTextColor3 = UIColor(red: 150/255.0, green: 150/255.0, blue: 150/255.0, alpha: 1)
private let ckReadingTextColor = UIColor.green
private let ckReadingHighlightColor = UIColor.yellow
private let ckReadingTextFont = UIFont.systemFont(ofSize: 13)
private let ckReadingHighlightFont = UIFont.boldSystemFont(ofSize: 14)

// The Objective-C side looks this class up by its bare name, which stays the same
// whether the compiler emits it into the `ContainerKit` framework module or into the
// separate `ContainerKitUI` target that SwiftPM builds.
@objc(CKSimpleReadingVC)
class CKSimpleReadingVC: UIViewController {

    var mainContent: UIView!
    var inputTextView: UITextView!
    var clearTextBtn: UIButton!

    var buttonsView: UIView!

    var keywordTfd: UITextField!
    var highlightBtn: UIButton!
    var filterBtn: UIButton!

    var controlBtn: UIButton!
    var cancelBtn: UIButton!

    private var _showStr: String? = nil
    private var _originStr: String? = nil

    private var _attributedStr: NSMutableAttributedString? = nil
    private var _editable: Bool = false

    private var _highlightedRanges: [NSRange] = []
    private let _textProcessingQueue = DispatchQueue(label: "com.example.ContainerKit.simpleReading.textProcessing",
                                                     qos: .userInitiated)
    private var _textProcessingToken = 0

    @objc override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    @objc convenience init(originalText: String? = nil,
                           editable: Bool) {
        self.init(nibName: nil, bundle: nil)

        self._originStr = originalText

        self._editable = editable

        self.modalPresentationStyle = .overFullScreen
    }

    override func loadView() {
        let rootView = UIView()
        rootView.backgroundColor = .clear
        rootView.tintColor = .clear
        view = rootView

        mainContent = UIView()
        mainContent.translatesAutoresizingMaskIntoConstraints = false
        mainContent.backgroundColor = .systemOrange
        rootView.addSubview(mainContent)

        keywordTfd = UITextField()
        keywordTfd.translatesAutoresizingMaskIntoConstraints = false
        keywordTfd.borderStyle = .roundedRect
        keywordTfd.clearButtonMode = .always
        keywordTfd.minimumFontSize = 17
        keywordTfd.font = UIFont.systemFont(ofSize: 14)
        keywordTfd.textColor = UIColor(red: 0.9994240403, green: 0.9855536819, blue: 0, alpha: 1)
        keywordTfd.tintColor = .white
        keywordTfd.backgroundColor = .black
        keywordTfd.autocorrectionType = .no
        keywordTfd.spellCheckingType = .no
        keywordTfd.keyboardAppearance = .light
        keywordTfd.returnKeyType = .done
        keywordTfd.smartInsertDeleteType = .no
        keywordTfd.smartQuotesType = .no
        keywordTfd.delegate = self
        mainContent.addSubview(keywordTfd)

        highlightBtn = UIButton(type: .system)
        highlightBtn.translatesAutoresizingMaskIntoConstraints = false
        _configureButton(highlightBtn, title: "Highlight", fontSize: 15)
        highlightBtn.addTarget(self, action: #selector(highlightClicked), for: .touchUpInside)
        mainContent.addSubview(highlightBtn)

        filterBtn = UIButton(type: .system)
        filterBtn.translatesAutoresizingMaskIntoConstraints = false
        _configureButton(filterBtn, title: "Filter", fontSize: 15)
        filterBtn.addTarget(self, action: #selector(filterClicked), for: .touchUpInside)
        mainContent.addSubview(filterBtn)

        inputTextView = UITextView()
        inputTextView.translatesAutoresizingMaskIntoConstraints = false
        inputTextView.backgroundColor = .black
        inputTextView.tintColor = .white
        inputTextView.textColor = .systemGreen
        inputTextView.font = UIFont.systemFont(ofSize: 14)
        inputTextView.indicatorStyle = .white
        inputTextView.showsHorizontalScrollIndicator = false
        inputTextView.textAlignment = .natural
        inputTextView.autocapitalizationType = .sentences
        mainContent.addSubview(inputTextView)

        clearTextBtn = UIButton(type: .system)
        clearTextBtn.translatesAutoresizingMaskIntoConstraints = false
        _configureButton(clearTextBtn, title: "x", fontSize: 15)
        clearTextBtn.tintColor = .clear
        clearTextBtn.setTitleColor(.systemGreen, for: .normal)
        clearTextBtn.layer.borderColor = UIColor.darkGray.cgColor
        clearTextBtn.layer.borderWidth = 1
        clearTextBtn.addTarget(self, action: #selector(clearLogBtnClicked), for: .touchUpInside)
        mainContent.addSubview(clearTextBtn)

        buttonsView = UIView()
        buttonsView.translatesAutoresizingMaskIntoConstraints = false
        buttonsView.backgroundColor = .clear
        mainContent.addSubview(buttonsView)

        cancelBtn = UIButton(type: .system)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        _configureButton(cancelBtn, title: "Cancel", fontSize: 15)
        cancelBtn.addTarget(self, action: #selector(cancelBtnClicked), for: .touchUpInside)
        buttonsView.addSubview(cancelBtn)

        controlBtn = UIButton(type: .system)
        controlBtn.translatesAutoresizingMaskIntoConstraints = false
        _configureButton(controlBtn, title: "Display", fontSize: 15)
        controlBtn.setTitle("Hidden", for: .selected)
        controlBtn.addTarget(self, action: #selector(controlBtnClicked(_:)), for: .touchUpInside)
        buttonsView.addSubview(controlBtn)

        NSLayoutConstraint.activate([
            mainContent.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 50),
            mainContent.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            mainContent.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            mainContent.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            keywordTfd.topAnchor.constraint(equalTo: mainContent.topAnchor, constant: 8),
            keywordTfd.leadingAnchor.constraint(equalTo: mainContent.leadingAnchor, constant: 8),
            keywordTfd.heightAnchor.constraint(equalToConstant: 34),

            filterBtn.topAnchor.constraint(equalTo: mainContent.topAnchor, constant: 8),
            filterBtn.trailingAnchor.constraint(equalTo: mainContent.trailingAnchor, constant: -8),
            filterBtn.widthAnchor.constraint(equalToConstant: 100),
            filterBtn.heightAnchor.constraint(equalToConstant: 34),

            highlightBtn.topAnchor.constraint(equalTo: mainContent.topAnchor, constant: 8),
            highlightBtn.trailingAnchor.constraint(equalTo: filterBtn.leadingAnchor, constant: -6),
            highlightBtn.widthAnchor.constraint(equalToConstant: 100),
            highlightBtn.heightAnchor.constraint(equalToConstant: 34),

            keywordTfd.trailingAnchor.constraint(equalTo: highlightBtn.leadingAnchor, constant: -12),

            buttonsView.leadingAnchor.constraint(equalTo: mainContent.leadingAnchor),
            buttonsView.trailingAnchor.constraint(equalTo: mainContent.trailingAnchor),
            buttonsView.bottomAnchor.constraint(equalTo: mainContent.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            buttonsView.heightAnchor.constraint(equalToConstant: 57),

            inputTextView.topAnchor.constraint(equalTo: mainContent.topAnchor, constant: 49),
            inputTextView.leadingAnchor.constraint(equalTo: mainContent.leadingAnchor, constant: 8),
            inputTextView.trailingAnchor.constraint(equalTo: mainContent.trailingAnchor, constant: -8),
            inputTextView.bottomAnchor.constraint(equalTo: buttonsView.topAnchor),

            clearTextBtn.topAnchor.constraint(equalTo: inputTextView.topAnchor, constant: 8),
            clearTextBtn.trailingAnchor.constraint(equalTo: inputTextView.trailingAnchor, constant: -10),
            clearTextBtn.widthAnchor.constraint(equalToConstant: 30),
            clearTextBtn.heightAnchor.constraint(equalToConstant: 30),

            cancelBtn.leadingAnchor.constraint(equalTo: buttonsView.leadingAnchor, constant: 25),
            cancelBtn.topAnchor.constraint(equalTo: buttonsView.topAnchor, constant: 10),
            cancelBtn.bottomAnchor.constraint(equalTo: buttonsView.bottomAnchor, constant: -9),

            controlBtn.trailingAnchor.constraint(equalTo: buttonsView.trailingAnchor, constant: -24),
            controlBtn.topAnchor.constraint(equalTo: buttonsView.topAnchor, constant: 10),
            controlBtn.bottomAnchor.constraint(equalTo: buttonsView.bottomAnchor, constant: -9),
            controlBtn.leadingAnchor.constraint(equalTo: cancelBtn.trailingAnchor, constant: 21),
            controlBtn.widthAnchor.constraint(equalTo: cancelBtn.widthAnchor)
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        _setupUI()
    }
}

extension CKSimpleReadingVC {

    private func _configureButton(_ button: UIButton, title: String, fontSize: CGFloat) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.boldSystemFont(ofSize: fontSize)
        button.setTitleColor(.black, for: .normal)
        button.setTitleColor(UIColor(white: 0.6666666667, alpha: 1), for: .disabled)
        button.contentHorizontalAlignment = .center
        button.contentVerticalAlignment = .center
    }

    private func _setupUI() {
        self.inputTextView.backgroundColor = UIColor.black
        self.keywordTfd.backgroundColor = UIColor.black

        self.mainContent.layer.cornerRadius = 8

        self.controlBtn.layer.borderColor = UIColor.black.cgColor
        self.controlBtn.layer.cornerRadius = 5
        self.controlBtn.layer.borderWidth = 2
        self.controlBtn.setBackgroundImage(UIImage.highlightedBackground(for: self.controlBtn, color: ckStaticTextColor3), for: .highlighted)

        self.cancelBtn.layer.borderColor = UIColor.black.cgColor
        self.cancelBtn.layer.cornerRadius = 5
        self.cancelBtn.layer.borderWidth = 2
        self.cancelBtn.setBackgroundImage(UIImage.highlightedBackground(for: self.cancelBtn, color: ckStaticTextColor3), for: .highlighted)

        self.clearTextBtn.layer.borderColor = UIColor.darkGray.cgColor
        self.clearTextBtn.layer.borderWidth = 1
        self.clearTextBtn.setBackgroundImage(UIImage.pixel(ofColor: ckStaticTextColor3), for: .highlighted)

        self.highlightBtn.layer.borderColor = UIColor.black.cgColor
        self.highlightBtn.layer.cornerRadius = 5
        self.highlightBtn.layer.borderWidth = 2
        self.highlightBtn.setBackgroundImage(UIImage.highlightedBackground(for: self.highlightBtn, color: ckStaticTextColor3), for: .highlighted)

        self.filterBtn.layer.borderColor = UIColor.black.cgColor
        self.filterBtn.layer.cornerRadius = 5
        self.filterBtn.layer.borderWidth = 2
        self.filterBtn.setBackgroundImage(UIImage.highlightedBackground(for: self.filterBtn, color: ckStaticTextColor3), for: .highlighted)

        if self._editable {
            self.inputTextView.isEditable = false
            self.clearTextBtn.isEnabled = true
        } else {
            self.inputTextView.isEditable = false
            self.clearTextBtn.isEnabled = false
        }

        self.reloadShowLogs()

        let tap = UITapGestureRecognizer(target: self, action: #selector(_endEditing))
        self.mainContent.addGestureRecognizer(tap)
    }

    func selfDismiss() {

        self._cancelTextProcessing()
        self.view.endEditing(true)
        if self.presentingViewController != nil {
            self.dismiss(animated: false, completion: nil)
        }
    }

    @objc private func _endEditing() {

        self.view.endEditing(true)
    }

    /// Filter: keep only lines containing the keyword (substring match).
    private func _filterKeyWords(txt: String) {
        guard let origin = self._originStr else { return }

        let token = _beginTextProcessing()
        self._textProcessingQueue.async {
            let filterStr = CKSimpleReadingVC._filteredText(source: origin, keyword: txt)
            let ranges = CKSimpleReadingVC._keywordRanges(keyTxt: txt, in: filterStr)
            let attributedStr = ranges.isEmpty ? nil : CKSimpleReadingVC._editingText(str: filterStr, highlightedRanges: ranges)

            DispatchQueue.main.async { [weak self] in
                guard let self = self, self._textProcessingToken == token else { return }

                self._showStr = filterStr
                self._highlightedRanges = ranges
                self._attributedStr = attributedStr
                if let attributedStr = attributedStr {
                    self.inputTextView.attributedText = attributedStr
                } else {
                    self._setPlainText(filterStr)
                }
                self._setTextProcessing(false)
            }
        }
    }

    /// Highlight: show full text with keyword occurrences in yellow/bold.
    private func _highlightKeyWords() {
        guard let origin = self._originStr else { return }

        let keyTxt = keywordTfd.text ?? ""
        let token = _beginTextProcessing()
        self._textProcessingQueue.async {
            let ranges = CKSimpleReadingVC._keywordRanges(keyTxt: keyTxt, in: origin)
            let attributedStr = ranges.isEmpty ? nil : CKSimpleReadingVC._editingText(str: origin, highlightedRanges: ranges)

            DispatchQueue.main.async { [weak self] in
                guard let self = self, self._textProcessingToken == token else { return }

                self._showStr = origin
                self._highlightedRanges = ranges
                self._attributedStr = attributedStr
                if let attributedStr = attributedStr {
                    self.inputTextView.attributedText = attributedStr
                } else {
                    self._setPlainText(origin)
                }
                self._setTextProcessing(false)
            }
        }
    }

    func reloadShowLogs() {
        if !self._highlightedRanges.isEmpty, let attributedStr = self._attributedStr {
            self.inputTextView.attributedText = attributedStr
        } else {
            _setPlainText(self._showStr ?? self._originStr ?? "")
        }
    }

    private func _setPlainText(_ str: String) {
        self.inputTextView.text = str
        self.inputTextView.textColor = ckReadingTextColor
        self.inputTextView.font = ckReadingTextFont
    }

    private func _beginTextProcessing() -> Int {
        self._textProcessingToken += 1
        self._setTextProcessing(true)
        return self._textProcessingToken
    }

    private func _cancelTextProcessing() {
        self._textProcessingToken += 1
        self._setTextProcessing(false)
    }

    private func _setTextProcessing(_ isProcessing: Bool) {
        self.keywordTfd.isEnabled = !isProcessing
        self.highlightBtn.isEnabled = !isProcessing
        self.filterBtn.isEnabled = !isProcessing
        self.controlBtn.isEnabled = !isProcessing
        self.clearTextBtn.isEnabled = !isProcessing && self._editable
    }

    private static func _filteredText(source: String, keyword: String) -> String {
        guard !keyword.isEmpty else { return source }

        var result = ""
        source.enumerateLines { line, _ in
            guard line.contains(keyword) else { return }
            if !result.isEmpty {
                result.append("\n")
            }
            result.append(line)
        }
        return result
    }

    private static func _keywordRanges(keyTxt: String, in sourceTxt: String) -> [NSRange] {
        guard !keyTxt.isEmpty, !sourceTxt.isEmpty else { return [] }

        let nsSource = sourceTxt as NSString
        var ranges = [NSRange]()
        var searchRange = NSRange(location: 0, length: nsSource.length)

        while searchRange.location < nsSource.length {
            let foundRange = nsSource.range(of: keyTxt, options: .caseInsensitive, range: searchRange)
            if foundRange.location == NSNotFound {
                break
            }

            ranges.append(foundRange)
            searchRange.location = foundRange.location + foundRange.length
            searchRange.length = nsSource.length - searchRange.location
        }

        return ranges
    }

    private static func _editingText(str: String, highlightedRanges: [NSRange] = []) -> NSMutableAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 2

        let attributedStr = NSMutableAttributedString(
            string: str,
            attributes: [
                .paragraphStyle: paragraphStyle,
                .foregroundColor: ckReadingTextColor,
                .font: ckReadingTextFont
            ]
        )

        for range in highlightedRanges {
            attributedStr.addAttributes([
                .foregroundColor: ckReadingHighlightColor,
                .font: ckReadingHighlightFont
            ], range: range)
        }

        return attributedStr
    }
}

extension CKSimpleReadingVC {

    @IBAction private func cancelBtnClicked() {

        self.selfDismiss()
    }

    @IBAction func controlBtnClicked(_ sender: UIButton) {
        self._cancelTextProcessing()

        if sender.isSelected {
            self.clearLogBtnClicked()
        } else {
            self.keywordTfd.attributedText = NSAttributedString(string: "")
            self._highlightedRanges.removeAll()
            self._attributedStr = nil
            self._showStr = _originStr
            self.reloadShowLogs()
        }
        sender.isSelected = !sender.isSelected
    }

    @IBAction private func clearLogBtnClicked() {
        self._cancelTextProcessing()
        self._showStr = ""
        self._highlightedRanges.removeAll()
        self._attributedStr = nil
        self.keywordTfd.attributedText = NSAttributedString(string: "")
        self.inputTextView.attributedText = NSAttributedString(string: "")
    }

    @IBAction private func filterClicked() {
        if keywordTfd.text?.count ?? 0 > 0 {
            if self._originStr != nil {
                self._filterKeyWords(txt: keywordTfd.text!)
            }
        } else {
            self._cancelTextProcessing()
            self._showStr = nil
            self._highlightedRanges.removeAll()
            self._attributedStr = nil
            self.reloadShowLogs()
        }

        self._endEditing()
    }

    @IBAction private func highlightClicked() {
        if keywordTfd.text?.count ?? 0 > 0 {
            if self._originStr != nil {
                self._highlightKeyWords()
            }
        } else {
            self._cancelTextProcessing()
            self._highlightedRanges.removeAll()
            self._attributedStr = nil
            self._setPlainText(_originStr ?? "")
        }

        self._endEditing()
    }
}

extension CKSimpleReadingVC: UITextFieldDelegate {

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {

        if textField == self.keywordTfd {
            self.highlightClicked()
        }

        self._endEditing()
        return true
    }

}

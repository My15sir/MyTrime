// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import UIKit

/// 候选栏：上面一行预编辑，下面一行横向滚动的候选词。
///
/// 没有组字时（且没有状态提示）整条栏是空的；引擎不可用时显示
/// ``InputControllerState/statusMessage``（如“请打开 MyTrime 完成部署”）。
@MainActor
public final class CandidateBarView: UIView {

    /// 固定高度：键盘总高 260pt = 候选栏 44pt + 键盘 216pt。
    public static let preferredHeight: CGFloat = 44

    public var theme: KeyboardTheme {
        didSet { applyTheme() }
    }

    /// 点击候选（index 相对整个候选列表）。
    public var onSelectCandidate: (@MainActor (Int) -> Void)?

    private let preeditLabel = UILabel()
    private let statusLabel = UILabel()
    private let collectionView: UICollectionView
    private var snapshot: InputSnapshot = .empty
    private var statusMessage: String?
    private var hasRendered = false

    private static let cellIdentifier = "candidate"

    public init(theme: KeyboardTheme) {
        self.theme = theme
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.estimatedItemSize = CGSize(width: 56, height: 28)
        layout.minimumInteritemSpacing = 6
        layout.minimumLineSpacing = 6
        layout.sectionInset = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        preeditLabel.font = .systemFont(ofSize: 12, weight: .regular)
        preeditLabel.lineBreakMode = .byTruncatingTail
        preeditLabel.isUserInteractionEnabled = false
        preeditLabel.accessibilityIdentifier = "candidate.preedit"
        addSubview(preeditLabel)

        statusLabel.font = .systemFont(ofSize: 13, weight: .regular)
        statusLabel.textAlignment = .left
        statusLabel.numberOfLines = 1
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.7
        statusLabel.isUserInteractionEnabled = false
        statusLabel.accessibilityIdentifier = "candidate.status"
        addSubview(statusLabel)

        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.alwaysBounceHorizontal = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(CandidateCell.self,
                                forCellWithReuseIdentifier: Self.cellIdentifier)
        addSubview(collectionView)

        applyTheme()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("CandidateBarView 只支持代码构建")
    }

    // MARK: - 更新

    public func update(snapshot: InputSnapshot, statusMessage: String?) {
        // 宿主的 textDidChange 会在每次上屏后再刷新一遍，内容没变就不重载。
        guard !hasRendered || snapshot != self.snapshot || statusMessage != self.statusMessage else {
            return
        }
        let candidatesChanged = !hasRendered
            || snapshot.candidates != self.snapshot.candidates
            || snapshot.highlightedIndex != self.snapshot.highlightedIndex
        hasRendered = true
        self.snapshot = snapshot
        self.statusMessage = statusMessage
        if candidatesChanged {
            collectionView.reloadData()
        }

        let composing = snapshot.isComposing || !snapshot.candidates.isEmpty
        preeditLabel.isHidden = !snapshot.isComposing
        preeditLabel.text = snapshot.preedit
        collectionView.isHidden = !composing
        statusLabel.isHidden = composing || statusMessage == nil
        statusLabel.text = statusMessage

        if candidatesChanged, composing, !snapshot.candidates.isEmpty {
            let index = snapshot.highlightedIndex
            // `scrollToItem` 在 bounds 为零（首次装配、面板尚未布局）时会抛异常，
            // 扩展进程里这属于致命错误，所以先确认已经布局过。
            if index >= 0, index < snapshot.candidates.count, collectionView.bounds.width > 0 {
                collectionView.scrollToItem(at: IndexPath(item: index, section: 0),
                                            at: .centeredHorizontally,
                                            animated: false)
            }
        }
    }

    // MARK: - 外观

    private func applyTheme() {
        backgroundColor = theme.candidateBarBackground
        preeditLabel.textColor = theme.preeditText
        statusLabel.textColor = theme.commentText
        collectionView.reloadData()
    }

    // MARK: - 布局

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let preeditHeight: CGFloat = 14
        preeditLabel.frame = CGRect(x: 10, y: 1, width: max(0, width - 20), height: preeditHeight)
        statusLabel.frame = CGRect(x: 10, y: 0, width: max(0, width - 20), height: bounds.height)
        collectionView.frame = CGRect(x: 0,
                                      y: preeditHeight + 2,
                                      width: width,
                                      height: max(0, bounds.height - preeditHeight - 2))
    }
}

// MARK: - 数据源

extension CandidateBarView: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    public func collectionView(_ collectionView: UICollectionView,
                               numberOfItemsInSection section: Int) -> Int {
        snapshot.candidates.count
    }

    public func collectionView(_ collectionView: UICollectionView,
                               cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Self.cellIdentifier,
                                                     for: indexPath)
        guard let candidateCell = cell as? CandidateCell,
              snapshot.candidates.indices.contains(indexPath.item)
        else {
            return cell
        }
        let candidate = snapshot.candidates[indexPath.item]
        candidateCell.configure(index: indexPath.item,
                                candidate: candidate,
                                isHighlighted: indexPath.item == snapshot.highlightedIndex,
                                theme: theme)
        return candidateCell
    }

    public func collectionView(_ collectionView: UICollectionView,
                               didSelectItemAt indexPath: IndexPath) {
        onSelectCandidate?(indexPath.item)
    }
}

// MARK: - 候选单元

/// 单个候选：`text` + 可选的小号 `comment`（来自 rime 的候选注释）。
@MainActor
final class CandidateCell: UICollectionViewCell {

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textAlignment = .center
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -9),
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
        ])
        contentView.layer.cornerRadius = 5
        contentView.layer.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CandidateCell 只支持代码构建")
    }

    func configure(index: Int,
                   candidate: InputCandidate,
                   isHighlighted: Bool,
                   theme: KeyboardTheme) {
        let text = NSMutableAttributedString(
            string: candidate.text,
            attributes: [
                .font: UIFont.systemFont(ofSize: 17, weight: .regular),
                .foregroundColor: isHighlighted ? theme.hilitedCandidateText : theme.candidateText,
            ]
        )
        if !candidate.comment.isEmpty {
            text.append(NSAttributedString(
                string: "  " + candidate.comment,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: theme.commentText,
                ]
            ))
        }
        label.attributedText = text
        contentView.backgroundColor = isHighlighted ? theme.hilitedCandidateBackground : .clear

        isAccessibilityElement = true
        accessibilityIdentifier = "candidate.\(index)"
        accessibilityLabel = candidate.text
        accessibilityTraits = .button
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let size = contentView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        var attributes = layoutAttributes
        attributes.frame.size.width = ceil(size.width)
        attributes.frame.size.height = layoutAttributes.frame.height
        return attributes
    }
}

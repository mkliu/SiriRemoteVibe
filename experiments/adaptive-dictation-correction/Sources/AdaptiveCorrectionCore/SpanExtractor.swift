public struct SpanExtractor {
    private enum Edit {
        case equal(Character)
        case delete(Character)
        case insert(Character)
        case substitute(Character, Character)
    }

    public let contextLength: Int

    public init(contextLength: Int = 8) {
        self.contextLength = contextLength
    }

    public func extract(original: String, edited: String) -> [CorrectionSpan] {
        let source = Array(original)
        let target = Array(edited)
        let edits = editScript(source: source, target: target)
        var spans: [CorrectionSpan] = []
        var sourceIndex = 0
        var editIndex = 0

        while editIndex < edits.count {
            if case .equal = edits[editIndex] {
                sourceIndex += 1
                editIndex += 1
                continue
            }

            let start = sourceIndex
            var wrong: [Character] = []
            var corrected: [Character] = []

            while editIndex < edits.count {
                switch edits[editIndex] {
                case .equal:
                    break
                case .delete(let character):
                    wrong.append(character)
                    sourceIndex += 1
                    editIndex += 1
                    continue
                case .insert(let character):
                    corrected.append(character)
                    editIndex += 1
                    continue
                case .substitute(let old, let new):
                    wrong.append(old)
                    corrected.append(new)
                    sourceIndex += 1
                    editIndex += 1
                    continue
                }
                break
            }

            let end = sourceIndex
            let leftStart = max(0, start - contextLength)
            let rightEnd = min(source.count, end + contextLength)
            spans.append(
                CorrectionSpan(
                    wrong: String(wrong),
                    corrected: String(corrected),
                    context: CorrectionContext(
                        left: String(source[leftStart..<start]),
                        right: String(source[end..<rightEnd])
                    ),
                    originalRange: start..<end
                )
            )
        }

        return spans
    }

    private func editScript(source: [Character], target: [Character]) -> [Edit] {
        let sourceCount = source.count
        let targetCount = target.count
        var distance = Array(
            repeating: Array(repeating: 0, count: targetCount + 1),
            count: sourceCount + 1
        )

        for index in 0...sourceCount {
            distance[index][0] = index
        }
        for index in 0...targetCount {
            distance[0][index] = index
        }

        if sourceCount > 0 && targetCount > 0 {
            for sourceIndex in 1...sourceCount {
                for targetIndex in 1...targetCount {
                    if source[sourceIndex - 1] == target[targetIndex - 1] {
                        distance[sourceIndex][targetIndex] = distance[sourceIndex - 1][targetIndex - 1]
                    } else {
                        distance[sourceIndex][targetIndex] = min(
                            distance[sourceIndex - 1][targetIndex - 1],
                            distance[sourceIndex - 1][targetIndex],
                            distance[sourceIndex][targetIndex - 1]
                        ) + 1
                    }
                }
            }
        }

        var reversed: [Edit] = []
        var sourceIndex = sourceCount
        var targetIndex = targetCount
        while sourceIndex > 0 || targetIndex > 0 {
            if sourceIndex > 0,
               targetIndex > 0,
               source[sourceIndex - 1] == target[targetIndex - 1],
               distance[sourceIndex][targetIndex] == distance[sourceIndex - 1][targetIndex - 1] {
                reversed.append(.equal(source[sourceIndex - 1]))
                sourceIndex -= 1
                targetIndex -= 1
            } else if sourceIndex > 0,
                      targetIndex > 0,
                      distance[sourceIndex][targetIndex] == distance[sourceIndex - 1][targetIndex - 1] + 1 {
                reversed.append(.substitute(source[sourceIndex - 1], target[targetIndex - 1]))
                sourceIndex -= 1
                targetIndex -= 1
            } else if sourceIndex > 0,
                      distance[sourceIndex][targetIndex] == distance[sourceIndex - 1][targetIndex] + 1 {
                reversed.append(.delete(source[sourceIndex - 1]))
                sourceIndex -= 1
            } else {
                reversed.append(.insert(target[targetIndex - 1]))
                targetIndex -= 1
            }
        }

        return reversed.reversed()
    }
}

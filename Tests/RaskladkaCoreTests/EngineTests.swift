import Testing
@testable import RaskladkaCore

@Suite struct AutoSwitch {
    @Test func russianTypedInEnglishIsConverted() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn ")
        #expect(d.screen == "привет ")
        #expect(d.layout == .ru)
    }

    @Test func englishTypedInRussianIsConverted() {
        let d = Driver(en: ["hello"])
        d.layout = .ru
        d.type("руддщ ")
        #expect(d.screen == "hello ")
        #expect(d.layout == .en)
    }

    @Test func realWordIsLeftAlone() {
        let d = Driver(en: ["herb"], ru: ["руки"])
        d.type("herb ")
        #expect(d.screen == "herb ")
        #expect(d.layout == .en)
    }

    @Test func gibberishInBothIsLeftAlone() {
        let d = Driver(ru: ["привет"])
        d.type("asdf ")
        #expect(d.screen == "asdf ")
        #expect(d.layout == .en)
    }

    @Test func punctuationIsReadByKey() {
        // Russian – PC: Shift+/ is ",", Shift+7 is "?", Shift+6 is ":", Shift+4 is ";".
        let d = Driver(ru: ["дела", "так"])
        d.type("ltkf? ")
        #expect(d.screen == "дела, ")
        d.switchTo(.en)
        d.type("ltkf& ")
        #expect(d.screen == "дела, дела? ")
        d.switchTo(.en)
        d.type("nfr^ ")
        #expect(d.screen == "дела, дела? так: ")
    }

    @Test func englishPunctuationTypedInRussian() {
        let d = Driver(en: ["hello", "yes"])
        d.layout = .ru
        d.type("Руддщ, ")
        #expect(d.screen == "Hello? ")
        d.switchTo(.ru)
        d.type("нуы! ")
        #expect(d.screen == "Hello? yes! ")
    }

    @Test func aKeyThatIsALetterInTheOtherLayoutStaysPunctuation() {
        // "," is "б": "приветб" is no word, so the comma stays.
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn, ")
        #expect(d.screen == "привет, ")
    }

    @Test func greetingAfterAClickInABrowser() {
        // The browser can't say what is before the caret: convert anyway.
        let d = Driver(ru: ["всем", "привет"])
        d.engine.isGlued = { _ in nil }
        d.press(.reset)
        d.type("Dctv ghbdtn ")
        #expect(d.screen == "Всем привет ")
    }

    @Test func slashIsReadAsTheRussianFullStop() {
        // "/" is not sentence punctuation in English text; in Russian – PC it is ".".
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn/ ")
        #expect(d.screen == "привет. ")
    }

    @Test func lettersOnlyWhenPunctuationWasMeant() {
        // "," is б in Russian, so the whole token would read "приветб".
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn, ")
        #expect(d.screen == "привет, ")
    }

    @Test func lettersOnPunctuationKeys() {
        // х, б, ю sit on [ , . in English.
        let d = Driver(ru: ["хорошо", "люблю"])
        d.type("[jhjij k.,k. ")
        #expect(d.screen == "хорошо люблю ")
    }

    @Test func digitsAreNeverConverted() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn1 ")
        #expect(d.screen == "ghbdtn1 ")
    }

    @Test func oddCapitalsAreNeverConverted() {
        let d = Driver(ru: ["привет"])
        d.type("gHbdtn ")
        #expect(d.screen == "gHbdtn ")
    }

    @Test func capitalisedAndCapsLock() {
        let d = Driver(ru: ["привет"])
        d.type("Ghbdtn ")
        #expect(d.screen == "Привет ")

        let e = Driver(ru: ["привет"])
        for k in Fixture.keys("ghbdtn", in: .en) {
            guard case let .char(code, shift, _) = k else { continue }
            e.press(.char(code: code, shift: shift, caps: true))
        }
        e.press(.space)
        #expect(e.screen == "ПРИВЕТ ")
    }

    @Test func twoLetterWordsGoByTheList() {
        let d = Driver()
        d.type("ns ")
        #expect(d.screen == "ты ")

        // "vs" is an abbreviation the dictionary knows: stays, even though "мы" is Russian.
        let e = Driver(en: ["vs"])
        e.type("vs ")
        #expect(e.screen == "vs ")

        // Two letters the list does not have: stays.
        let f = Driver(ru: ["ки"])
        f.type("rb ")
        #expect(f.screen == "rb ")
    }

    @Test func singleLetterGoesAlongWithTheNextWord() {
        let d = Driver(ru: ["тебя", "люблю"])
        d.type("z nt,z k.,k. ")
        #expect(d.screen == "я тебя люблю ")
    }

    @Test func singleLetterAloneStays() {
        let d = Driver()
        d.type("z ")
        #expect(d.screen == "z ")
    }

    @Test func keysTypedRightAfterASwitchLandInTheNewLayout() {
        let d = Driver(ru: ["привет", "мир"])
        d.type("ghbdtn ")
        d.layout = .en // macOS has not applied the switch yet
        let v = d.type("vbh")
        #expect(v == [.passAs("м"), .passAs("и"), .passAs("р")])
        d.layout = .ru
        d.type(" ")
        #expect(d.screen == "привет мир ")
    }

    @Test func returnConvertsAndForgets() {
        let d = Driver(ru: ["привет"])
        d.press(Fixture.keys("g", in: .en)[0])
        d.type("hbdtn")
        d.press(.enter)
        #expect(d.screen == "привет\n")
        // No undo across a line break.
        d.wait()
        #expect(d.press(.backspace) == .pass)
    }

    @Test func longTokensAreNeverConverted() {
        let d = Driver(ru: ["привет"])
        d.type(String(repeating: "a", count: 41) + " ghbdtn ")
        #expect(d.screen.hasSuffix(" привет "))
        let e = Driver(ru: [String(repeating: "ф", count: 41)])
        e.type(String(repeating: "a", count: 41) + " ")
        #expect(e.layout == .en)
    }

    @Test func excludedAppDoesNotAutoSwitch() {
        let d = Driver(ru: ["привет"])
        d.auto = false
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn ")
        d.hotkey()
        #expect(d.screen == "привет ")
    }

    @Test func manualLayoutSwitchMidWordForgetsTheWord() {
        let d = Driver(ru: ["привет"])
        d.type("ghb")
        d.layout = .ru
        d.engine.inputSourceChanged(to: .ru, now: d.now)
        d.type("дтн ")
        #expect(d.screen == "ghbдтн ")
    }
}

@Suite struct Undo {
    @Test func backspaceRightAfterAConversionUndoesIt() {
        let d = Driver(ru: ["привет"])
        d.engine.backspaceUndo = true    // the menu option
        d.type("ghbdtn ")
        d.press(.backspace)
        #expect(d.screen == "ghbdtn ")
        #expect(d.layout == .en)
        // One undo is not enough to ask: it may have been a stray Backspace.
        #expect(d.engine.rules.isEmpty)
    }

    @Test func secondUndoOfTheSameWordOffersARule() {
        let d = Driver(ru: ["привет"])
        d.engine.backspaceUndo = true    // the menu option
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        d.type("ghbdtn ")
        d.press(.backspace)
        #expect(asked.isEmpty)
        d.wait()
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn привет ")
        d.press(.backspace)
        #expect(asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en)])
        // Nothing is remembered until the user picks a rule.
        #expect(d.engine.rules.isEmpty)
    }

    @Test func backspaceAfterAPauseIsJustABackspace() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn ")
        d.now += 2
        #expect(d.press(.backspace) == .pass)
        #expect(d.screen == "привет")
    }

    @Test func backspaceLaterIsJustABackspace() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn ")
        d.wait()
        d.type("а")
        #expect(d.press(.backspace) == .pass)
        #expect(d.engine.rules.isEmpty)
    }

    @Test func backspaceIntoAWordResumesIt() {
        let d = Driver(ru: ["привет"])
        d.type("ghbd ")
        d.press(.backspace)
        d.type("tn ")
        #expect(d.screen == "привет ")
    }

    @Test func savedRulesAreReported() {
        let d = Driver(ru: ["привет"])
        var got: [ExceptionRule] = []
        d.engine.onRulesChange = { got = $0 }
        d.engine.addRule(ExceptionRule(.prefix, "GHB"))
        #expect(got == [ExceptionRule(.prefix, "ghb")])
        d.engine.removeRule(got[0])
        #expect(got.isEmpty)
    }
}

@Suite struct Hotkey {
    @Test func convertsTheWordBeingTyped() {
        let d = Driver()
        d.type("ghbd")
        d.hotkey()
        #expect(d.screen == "прив")
        #expect(d.layout == .ru)
        d.type("ет ")
        #expect(d.screen == "привет ")
    }

    @Test func convertsTheLastWordAndItsSpaces() {
        let d = Driver()
        d.type("ghbdtn  ")
        d.hotkey()
        #expect(d.screen == "привет  ")
        d.hotkey()
        #expect(d.screen == "ghbdtn  ")
        #expect(d.layout == .en)
    }

    @Test func revertingTheSameWordTwiceOffersARule() {
        let d = Driver(ru: ["привет"])
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        d.type("ghbdtn ")
        d.wait()
        d.hotkey()
        #expect(d.screen == "ghbdtn ")
        #expect(asked.isEmpty)
        d.type("ghbdtn ")
        d.wait()
        d.hotkey()
        #expect(asked.count == 1)
        #expect(d.screen == "ghbdtn ghbdtn ")
    }

    @Test func backspaceAndHotkeyRevertsCountTogether() {
        let d = Driver(ru: ["привет"])
        d.engine.backspaceUndo = true    // the menu option
        var asked = 0
        d.engine.onSuggest = { _ in asked += 1 }
        d.type("ghbdtn ")
        d.press(.backspace)
        d.wait()
        d.type("ghbdtn ")
        d.wait()
        d.hotkey()
        #expect(asked == 1)
    }

    @Test func differentWordsDoNotAdd() {
        let d = Driver(ru: ["привет", "мир"])
        d.engine.backspaceUndo = true    // the menu option
        var asked = 0
        d.engine.onSuggest = { _ in asked += 1 }
        d.type("ghbdtn ")
        d.press(.backspace)
        d.wait()
        d.type("vbh ")
        d.press(.backspace)
        #expect(asked == 0)
    }

    @Test func withNothingTypedItSwitchesLayout() {
        let d = Driver()
        #expect(d.hotkey() == [.select(.ru)])
        #expect(d.hotkey() == [.select(.en)])
    }

    @Test func clickForgetsEverything() {
        let d = Driver()
        d.type("ghbdtn ")
        d.press(.reset)
        #expect(d.hotkey() == [.select(.ru)])
    }
}

@Suite struct Taps {
    @Test func rightOptionTap() {
        var t = TapDetector(hotkey: .rightOption)
        do { let r = t.modifier(code: 61, down: true, alone: true, now: 1); #expect(!r) }
        do { let r = t.modifier(code: 61, down: false, alone: true, now: 1.1); #expect(r) }
    }

    @Test func rightOptionWithAKeyIsNotATap() {
        var t = TapDetector(hotkey: .rightOption)
        _ = t.modifier(code: 61, down: true, alone: true, now: 1)
        t.interrupt()
        do { let r = t.modifier(code: 61, down: false, alone: true, now: 1.1); #expect(!r) }
    }

    @Test func heldTooLongIsNotATap() {
        var t = TapDetector(hotkey: .rightOption)
        _ = t.modifier(code: 61, down: true, alone: true, now: 1)
        do { let r = t.modifier(code: 61, down: false, alone: true, now: 2); #expect(!r) }
    }

    @Test func withAnotherModifierIsNotATap() {
        var t = TapDetector(hotkey: .rightOption)
        _ = t.modifier(code: 61, down: true, alone: false, now: 1)
        do { let r = t.modifier(code: 61, down: false, alone: true, now: 1.1); #expect(!r) }
    }

    @Test func doubleShift() {
        var t = TapDetector(hotkey: .doubleShift)
        _ = t.modifier(code: 56, down: true, alone: true, now: 1)
        do { let r = t.modifier(code: 56, down: false, alone: true, now: 1.05); #expect(!r) }
        _ = t.modifier(code: 60, down: true, alone: true, now: 1.2)
        do { let r = t.modifier(code: 60, down: false, alone: true, now: 1.25); #expect(r) }
    }

    @Test func slowDoubleShiftIsNot() {
        var t = TapDetector(hotkey: .doubleShift)
        _ = t.modifier(code: 56, down: true, alone: true, now: 1)
        _ = t.modifier(code: 56, down: false, alone: true, now: 1.05)
        _ = t.modifier(code: 56, down: true, alone: true, now: 2)
        do { let r = t.modifier(code: 56, down: false, alone: true, now: 2.05); #expect(!r) }
    }

    @Test func shiftForACapitalIsNot() {
        var t = TapDetector(hotkey: .doubleShift)
        _ = t.modifier(code: 56, down: true, alone: true, now: 1)
        t.interrupt() // the letter
        _ = t.modifier(code: 56, down: false, alone: true, now: 1.1)
        _ = t.modifier(code: 56, down: true, alone: true, now: 1.2)
        do { let r = t.modifier(code: 56, down: false, alone: true, now: 1.25); #expect(!r) }
    }
}

@Suite struct TextRules {
    @Test func trim() {
        #expect(Rules.trim("(ghbdtn?").core == "ghbdtn")
        #expect(Rules.trim("(ghbdtn?").lead == 1)
        #expect(Rules.trim("...").core == "")
    }

    @Test func cleanWords() {
        #expect(Rules.isCleanWord("кто-то", in: .ru))
        #expect(Rules.isCleanWord("don't", in: .en))
        #expect(!Rules.isCleanWord("пр.вет", in: .ru))
        #expect(!Rules.isCleanWord("привет", in: .en))
        #expect(!Rules.isCleanWord("-то", in: .ru))
    }

    @Test func oddCase() {
        #expect(Rules.oddCase("iPhone"))
        #expect(!Rules.oddCase("Hello"))
        #expect(!Rules.oddCase("NASA"))
    }
}

@Suite struct ReviewFindings {
    @Test func hotkeyRevertsAConversionThatKeptPunctuation() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn, ")
        #expect(d.screen == "привет, ")
        d.wait()
        d.hotkey()
        #expect(d.screen == "ghbdtn, ")
        #expect(d.layout == .en)
    }

    @Test func hotkeyRevertsACarriedShortWordToo() {
        let d = Driver(ru: ["тебя"])
        d.type("z nt,z ")
        #expect(d.screen == "я тебя ")
        d.wait()
        d.hotkey()
        #expect(d.screen == "z nt,z ")
        #expect(d.layout == .en)
    }

    @Test func shortAllCapsAbbreviationsStay() {
        let d = Driver(ru: ["сущ"])
        d.type("DJ CEO NJ ")
        #expect(d.screen == "DJ CEO NJ ")
        #expect(d.layout == .en)
    }

    @Test func wordGluedToTextOnScreenIsNotConverted() {
        let d = Driver(ru: ["привет"])
        d.screen = "Pr"      // already there when we started watching
        d.type("ghbdtn ")
        #expect(d.screen == "Prghbdtn ")
    }

    @Test func wordAfterAClickIsConvertedWhenNothingIsGluedToIt() {
        let d = Driver(ru: ["привет"])
        d.screen = "text "
        d.press(.reset)
        d.type("ghbdtn ")
        #expect(d.screen == "text привет ")
    }

    @Test func unknownSurroundingsStillConvert() {
        let d = Driver(ru: ["привет"])
        d.engine.isGlued = { _ in nil }
        d.type("ghbdtn ")
        #expect(d.screen == "привет ")
    }

    @Test func backspaceWithNothingTrackedMakesTheNextWordUnsure() {
        let d = Driver(ru: ["привет"])
        d.screen = "Prx"
        d.press(.backspace)
        d.type("ghbdtn ")
        #expect(d.screen == "Prghbdtn ")
    }

    @Test func layoutChangeWithoutNoticeStartsANewToken() {
        let d = Driver(ru: ["привет"])
        d.type("ghb")
        d.layout = .ru        // switched by hand, notification not here yet
        d.type("дтн")
        d.hotkey()
        #expect(d.screen == "ghblny")
    }

    @Test func lateNoticeOfOurOwnSwitchKeepsTheWord() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn ")
        d.wait()
        d.engine.inputSourceChanged(to: .ru, now: d.now)
        d.hotkey()
        #expect(d.screen == "ghbdtn ")
    }
}

@Suite struct Rules_ {
    @Test func kinds() {
        #expect(ExceptionRule(.exact, "ghbdtn").matches("Ghbdtn"))
        #expect(!ExceptionRule(.exact, "ghbdtn").matches("ghbdtns"))
        #expect(ExceptionRule(.prefix, "ghb").matches("ghbdtn"))
        #expect(!ExceptionRule(.prefix, "hbd").matches("ghbdtn"))
        #expect(ExceptionRule(.suffix, "dtn").matches("ghbdtn"))
        #expect(ExceptionRule(.contains, "bdt").matches("ghbdtn"))
        #expect(!ExceptionRule(.contains, "").matches("ghbdtn"))
    }

    @Test func encoding() {
        let r = ExceptionRule(.prefix, "ghb")
        #expect(r.encoded == "prefix:ghb")
        #expect(ExceptionRule(encoded: "prefix:ghb") == r)
        // The old learned-words list holds bare words.
        #expect(ExceptionRule(encoded: "ghbdtn") == ExceptionRule(.exact, "ghbdtn"))
        #expect(ExceptionRule(encoded: "suffix:") == nil)
    }

    @Test func aPrefixRuleStopsConversion() {
        let d = Driver(ru: ["привет", "привезти", "мир"])
        d.engine.addRule(ExceptionRule(.prefix, "ghbd"))
        d.type("ghbdtn ghbdtpnb ")
        #expect(d.screen == "ghbdtn ghbdtpnb ")
        d.type("vbh ")
        #expect(d.screen == "ghbdtn ghbdtpnb мир ")
    }

    @Test func rulesMatchTheLettersOfAWordWithPunctuation() {
        let d = Driver(ru: ["привет"])
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn"))
        d.type("ghbdtn, ")
        #expect(d.screen == "ghbdtn, ")
    }

    @Test func rulesStopACarriedShortWord() {
        let d = Driver(ru: ["тебя"])
        d.engine.addRule(ExceptionRule(.exact, "z"))
        d.type("z nt,z ")
        #expect(d.screen == "z тебя ")
    }

    @Test func forgetClearsRules() {
        let d = Driver(ru: ["привет"])
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn"))
        d.engine.forget()
        d.type("ghbdtn ")
        #expect(d.screen == "привет ")
    }
}


/// Words the engine left alone and the user fixed by hand: the second time,
/// it offers to always switch them.
@Suite struct AlwaysRules {
    // "ghbdtn" -> "привет", which this dictionary does not know, so nothing converts by itself.
    func driver() -> (Driver, Box) {
        let d = Driver()
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return (d, box)
    }
    final class Box { var asked: [RuleSuggestion] = [] }

    @Test func hotkeyTwiceOffersToAlwaysSwitch() {
        let (d, box) = driver()
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn ")
        d.hotkey()
        #expect(d.screen == "привет ")
        #expect(box.asked.isEmpty)
        d.switchTo(.en)
        d.type("ghbdtn ")
        d.hotkey()
        #expect(box.asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en, convert: true)])
    }

    @Test func hotkeyWhileTypingCountsToo() {
        let (d, box) = driver()
        d.type("ghbdtn")
        d.hotkey()
        d.type(" ")
        d.switchTo(.en)
        d.type("ghbdtn")
        d.hotkey()
        #expect(box.asked.isEmpty)      // counted when the word ends
        d.type(" ")
        #expect(box.asked.count == 1)
        #expect(box.asked.first?.convert == true)
    }

    @Test func flippingBackDoesNotCount() {
        let (d, box) = driver()
        for _ in 0..<3 {
            d.type("ghbdtn ")
            d.hotkey()
            d.hotkey()
            #expect(d.screen.hasSuffix("ghbdtn "))
            d.switchTo(.en)
        }
        #expect(box.asked.isEmpty)
    }

    @Test func erasingAndRetypingInTheOtherLayoutCounts() {
        let (d, box) = driver()
        d.type("ghbdtn ")
        d.backspace(7)
        d.switchTo(.ru)
        d.type("привет ")
        #expect(d.screen == "привет ")
        #expect(box.asked.isEmpty)
        // Second time, noticed before Space.
        d.switchTo(.en)
        d.type("ghbdtn")
        d.backspace(6)
        d.switchTo(.ru)
        d.type("привет ")
        #expect(box.asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en, convert: true)])
    }

    @Test func hotkeyAndRetypeAddUp() {
        let (d, box) = driver()
        d.type("ghbdtn ")
        d.hotkey()
        d.switchTo(.en)
        d.type("ghbdtn ")
        d.backspace(7)
        d.switchTo(.ru)
        d.type("привет ")
        #expect(box.asked.count == 1)
    }

    @Test func retypingSomethingElseDoesNotCount() {
        let (d, box) = driver()
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(7)
            d.switchTo(.ru)
            d.type("мир ")        // another word
            d.switchTo(.en)
            d.type("ghbdt")
            d.backspace(5)
            d.type("ghbdtn ")      // a typo fixed in the same layout
        }
        #expect(box.asked.isEmpty)
    }

    @Test func retypingLongAfterDoesNotCount() {
        let (d, box) = driver()
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(7)
            d.now += Engine.retypeWindow + 1
            d.switchTo(.ru)
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func anAlwaysRuleConvertsAWordTheDictionaryDoesNotKnow() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn ")
        #expect(d.screen == "привет ")
        #expect(d.layout == .ru)
    }

    @Test func anAlwaysRuleBeatsTheDictionary() {
        // The typed text is a word too ("vs" style clash), yet the user asked for it.
        let d = Driver(en: ["ghbdtn"])
        d.engine.addRule(ExceptionRule(.prefix, "ghbd", convert: true))
        d.type("ghbdtn ")
        #expect(d.screen == "привет ")
    }

    @Test func anAlwaysRuleKeepsSentencePunctuation() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn! ")
        #expect(d.screen == "привет! ")
    }

    @Test func aConvertedWordIsNotCountedAgain() {
        let (d, box) = driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn ")
        d.hotkey()            // puts it back: that is a revert, not a manual fix
        #expect(d.screen == "ghbdtn ")
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func oppositeRuleForTheSameLettersIsReplaced() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn"))
        #expect(d.engine.rules == [ExceptionRule(.exact, "ghbdtn")])
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        #expect(d.engine.rules == [ExceptionRule(.exact, "ghbdtn", convert: true)])
    }

    @Test func encoding() {
        let r = ExceptionRule(.prefix, "ghb", convert: true)
        #expect(r.encoded == "+prefix:ghb")
        #expect(ExceptionRule(encoded: "+prefix:ghb") == r)
        #expect(ExceptionRule(encoded: "prefix:ghb")?.convert == false)
        #expect(ExceptionRule(encoded: "+exact:") == nil)
    }
}

/// Review round 1 of always-switch rules.
@Suite struct AlwaysRulesReview {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func backspaceIntoAConvertedWordThenHotkeyIsNotAFix() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            #expect(d.screen.hasSuffix("привет "))
            d.wait()                 // past the undo window
            d.backspace(1)
            d.hotkey()
            #expect(d.screen.hasSuffix("ghbdtn"))
            d.type(" ")
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func erasingAConvertedWordAndRetypingIsNotAFix() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.wait()
            d.backspace(7)
            d.switchTo(.en)
            d.type("ghbdtn ")
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func revertThenReapplyIsNotAFix() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.hotkey()               // put back
            d.hotkey()               // and convert again
            #expect(d.screen.hasSuffix("привет "))
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func aWordTheEngineWouldConvertAnywayIsNotCounted() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn")
            d.backspace(6)
            d.switchTo(.ru)
            d.type("привет ")
            d.switchTo(.en)
            d.type("ghbdtn")
            d.hotkey()
            d.type(" ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aMatchingNeverRuleStopsTheOffer() {
        let d = Driver()
        let box = watch(d)
        d.engine.addRule(ExceptionRule(.prefix, "ghb"))
        for _ in 0..<4 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.hotkey()
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aForcedWordKeepsAnyPunctuationAsTyped() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn; ")
        #expect(d.screen == "привет; ")
        d.switchTo(.en)
        d.type("ghbdtn' ")
        #expect(d.screen == "привет; привет' ")
    }

    @Test func noOfferWhenAutomaticSwitchingIsOff() {
        let d = Driver()
        let box = watch(d)
        d.auto = false
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.hotkey()
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(7)
            d.switchTo(.ru)
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func switchingAppsForgetsTheErasedWord() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(7)
            d.engine.leave()          // a click, another app
            d.switchTo(.ru)
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }
}

/// Review round 2 of always-switch rules.
@Suite struct AlwaysRulesReview2 {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func aForcedWordStartingOnALetterKeyConvertsWhole() {
        // ";" is "ж" in Russian: the rule is about all of ";bpym".
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, ";bpym", convert: true))
        d.type(";bpym ")
        #expect(d.screen == "жизнь ")
    }

    @Test func handFixOfAWordStartingOnALetterKeyOffersAllOfIt() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type(";bpym ")
            d.hotkey()
        }
        #expect(box.asked == [RuleSuggestion(typed: ";bpym", converted: "жизнь", layout: .en, convert: true)])
        d.engine.addRule(ExceptionRule(.exact, box.asked[0].typed, convert: true))
        d.switchTo(.en)
        d.type(";bpym ")
        #expect(d.screen.hasSuffix("жизнь "))
    }

    @Test func aForcedWordWithAFinalLetterKeyFlipsIt() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "k.,k.", convert: true))
        d.type("k.,k. ")
        #expect(d.screen == "люблю ")
    }

    @Test func exclamationAfterAForcedWordStays() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn! ")
        #expect(d.screen == "привет! ")
    }

    @Test func hotkeyMidWordThenTypingOnIsNotAFix() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghb")
            d.hotkey()
            d.type("вет ", in: .ru)
        }
        #expect(box.asked.isEmpty)
    }

    @Test func hotkeyMidWordUndoneBeforeSpaceIsNotAFix() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn")
            d.hotkey()
            d.hotkey()
            d.type(" ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aWordTheEngineWouldConvertWithPunctuationIsNotCounted() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn,")
            d.hotkey()
            d.type(" ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aConvertedWordReclosedWithSpaceIsStillOurs() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.wait()
            d.backspace(1)
            d.type(" ")
            d.hotkey()
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func revertReapplyRevertIsNotAFix() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.hotkey()
            d.hotkey()
            d.hotkey()
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }

    @Test func aRealWordIsNeverOfferedForAlwaysSwitching() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("привет ")
            d.hotkey()
        }
        #expect(box.asked.isEmpty)
    }
}

/// Review round 3 of always-switch rules.
@Suite struct AlwaysRulesReview3 {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func partSwitchedTypedOnAndSwitchedAgainCountsWhatIsOnScreen() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghb")
            d.hotkey()                   // при
            d.type("вет", in: .ru)       // привет
            d.hotkey()                   // ghbdtn
            d.type(" ")
        }
        // The screen says "ghbdtn": the second switch turned "привет" into it.
        #expect(box.asked == [RuleSuggestion(typed: "привет", converted: "ghbdtn", layout: .ru, convert: true)])
    }

    @Test func anExactRuleFiresBeforeACommaOrFullStop() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, ";bpym", convert: true))
        for w in [";bpym, ", ";bpym. ", ";bpym? "] {
            d.switchTo(.en)
            d.type(w)
        }
        // "?" is Shift+/, which is "," in Russian – PC.
        #expect(d.screen == "жизнь, жизнь. жизнь, ")
    }

    @Test func prefixAndContainsRulesLeavePunctuationKeysAtTheEnds() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.prefix, "ghb", convert: true))
        d.type("ghbdtn; ")
        #expect(d.screen == "привет; ")
        let e = Driver()
        e.engine.addRule(ExceptionRule(.contains, "bdt", convert: true))
        e.type("'ghbdtn' ")
        #expect(e.screen == "'привет' ")
    }

    @Test func aPrefixRuleMadeFromALeadingLetterKeyStillWorks() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.prefix, ";bp", convert: true))
        d.type(";bpym ")
        #expect(d.screen == "жизнь ")
    }

    @Test func switchingBackAfterBackspaceUncounts() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.hotkey()                   // counted
            d.backspace(1)
            d.hotkey()                   // back to ghbdtn
            d.type(" ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func switchingARetypedWordBackUncounts() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(7)
            d.switchTo(.ru)
            d.type("привет ")            // counted
            d.hotkey()                   // back to ghbdtn
        }
        #expect(box.asked.isEmpty)
    }
}

/// Review round 4 of always-switch rules.
@Suite struct AlwaysRulesReview4 {
    @Test func revertingAForcedWordTwiceOffersANeverRuleThatWorks() {
        let d = Driver()
        d.engine.backspaceUndo = true    // the menu option
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        d.engine.addRule(ExceptionRule(.exact, ";bpym", convert: true))
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type(";bpym ")
            d.backspace(1)
        }
        #expect(asked == [RuleSuggestion(typed: "bpym", converted: "жизнь", layout: .en)])
        d.engine.addRule(ExceptionRule(.exact, asked[0].typed))
        d.switchTo(.en)
        let before = d.screen
        d.type(";bpym ")
        #expect(d.screen == before + ";bpym ")
    }

    @Test func eraseRetypeAndHotkeyInOneWordCountsOnce() {
        let d = Driver()
        var asked = 0
        d.engine.onSuggest = { _ in asked += 1 }
        d.type("ghbdtn")
        d.backspace(6)
        d.type("ghbdtn")
        d.hotkey()
        d.type(" ")
        #expect(asked == 0)
    }

    @Test func aShortWordBeforeAForcedWordGoesAlong() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "nt,z", convert: true))
        d.type("z nt,z ")
        #expect(d.screen == "я тебя ")
    }
}

/// Two-letter words the macOS spell checker accepts but nobody means ("ye", "цу").
@Suite struct TwoLetterWords {
    @Test func spellCheckerJunkTypedInEnglishIsConverted() {
        let d = Driver(en: ["ye", "pf", "bp", "kb", "vs"])
        for (typed, meant) in [("ye", "ну"), ("pf", "за"), ("bp", "из"), ("kb", "ли")] {
            d.switchTo(.en)
            d.screen = ""
            d.type(typed + " ")
            #expect(d.screen == meant + " ", "\(typed)")
        }
    }

    @Test func spellCheckerJunkTypedInRussianIsConverted() {
        let d = Driver(ru: ["цу", "ру", "ща", "фт", "ин", "гы", "шт"])
        for (typed, meant) in [("цу", "we"), ("ру", "he"), ("ща", "of"), ("фт", "an"), ("ин", "by"), ("гы", "us"), ("шт", "in")] {
            d.switchTo(.ru)
            d.screen = ""
            d.type(typed + " ")
            #expect(d.screen == meant + " ", "\(typed)")
        }
    }

    @Test func vsIsKept() {
        let d = Driver(en: ["vs"])
        d.type("vs ")
        #expect(d.screen == "vs ")
    }

    @Test func yeInASentence() {
        let d = Driver(en: ["ye"], ru: ["ладно"])
        d.type("ye kflyj ")
        #expect(d.screen == "ну ладно ")
    }
}

/// Fixing a word by switching the layout first, then deleting it, then retyping.
@Suite struct SwitchFirstThenRetype {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }
    static let creditop = RuleSuggestion(typed: "Скувшещз", converted: "Creditop", layout: .ru, convert: true)

    @Test func switchThenBackspaceThenRetype() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз ")
            d.switchTo(.en)
            d.backspace(9)
            d.type("Creditop ")
        }
        #expect(d.screen == "Creditop Creditop ")
        #expect(box.asked == [Self.creditop])
    }

    @Test func switchMidWordThenBackspaceThenRetype() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз")
            d.switchTo(.en)
            d.backspace(8)
            d.type("Creditop ")
        }
        #expect(box.asked == [Self.creditop])
    }

    @Test func optionBackspaceThenSwitchThenRetype() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз ")
            d.press(.deleteWord)
            d.switchTo(.en)
            d.type("Creditop ")
        }
        #expect(d.screen == "Creditop Creditop ")
        #expect(box.asked == [Self.creditop])
    }

    @Test func switchThenOptionBackspaceThenRetype() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз")
            d.switchTo(.en)
            d.press(.deleteWord)
            d.type("Creditop ")
        }
        #expect(box.asked == [Self.creditop])
    }

    @Test func deletingOnlyPartOfItIsNotAFix() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз ")
            d.switchTo(.en)
            d.backspace(4)
            d.type("Creditop ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func typingBeforeDeletingIsNotAFix() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз ")
            d.switchTo(.en)
            d.type("x")
            d.backspace(10)
            d.type("Creditop ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func anotherAppInBetweenIsNotAFix() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.ru)
            d.type("Скувшещз ")
            d.engine.leave()
            d.switchTo(.en)
            d.backspace(9)
            d.type("Creditop ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func optionBackspaceOnAConvertedWordIsNotAFix() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")             // converted to привет
            d.wait()
            d.press(.deleteWord)
            d.switchTo(.en)
            d.type("ghbdtn ")
        }
        #expect(box.asked.allSatisfy { !$0.convert })
    }
}

/// Review of switch-first retype tracking.
@Suite struct SwitchFirstReview {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func partlyDeletedThenSwitchedThenFinished() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(3)
            d.switchTo(.ru)
            d.backspace(4)
            d.type("привет ")
        }
        #expect(box.asked.count == 1)
    }

    @Test func partlyDeletedThenOptionBackspace() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(3)
            d.press(.deleteWord)
            d.switchTo(.ru)
            d.type("привет ")
        }
        #expect(box.asked.count == 1)
    }

    @Test func returnForgetsTheWord() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn")
            d.press(.enter)
            d.backspace(6)          // the newline and five letters: "g" is still there
            d.switchTo(.ru)
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aSpaceAfterTheSwitchForgetsTheWord() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.switchTo(.ru)
            d.type(" ")
            d.backspace(7)          // the new space and "htn ": the word is not gone
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }

    @Test func theDroppedWordExpires() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.switchTo(.ru)
            d.now += Engine.retypeWindow + 1
            d.backspace(7)
            d.type("привет ")
        }
        #expect(box.asked.isEmpty)
    }
}

/// Backspace after an automatic fix just deletes (the default); putting a fix
/// back is the hotkey, or deleting the word and typing the original again.
@Suite struct BackspaceDeletes {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func backspaceRightAfterAFixDeletesTheSpace() {
        let d = Driver(ru: ["привет"])
        d.type("ghbdtn ")
        #expect(d.press(.backspace) == .pass)
        #expect(d.screen == "привет")
        #expect(d.layout == .ru)
        d.type("! ")
        #expect(d.screen == "привет! ")
    }

    @Test func backspaceFixesTheEndingOfAConvertedWord() {
        let d = Driver(ru: ["привет", "приветы"])
        d.type("ghbdtn ")
        d.backspace(1)
        d.type("ы ")
        #expect(d.screen == "приветы ")
    }

    @Test func deletingAFixAndTypingTheOriginalKeepsIt() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        d.type("ghbdtn ")
        d.backspace(7)
        d.switchTo(.en)
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn ")
        #expect(box.asked.isEmpty)
        // Second time: offer to stop changing it.
        d.wait()
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn привет ")
        d.backspace(7)
        d.switchTo(.en)
        d.type("ghbdtn ")
        #expect(d.screen == "ghbdtn ghbdtn ")
        #expect(box.asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en)])
    }

    @Test func optionBackspaceOnAFixThenTheOriginal() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.press(.deleteWord)
            d.switchTo(.en)
            d.type("ghbdtn ")
        }
        #expect(d.screen == "ghbdtn ghbdtn ")
        #expect(box.asked.count == 1)
        #expect(box.asked.first?.convert == false)
    }

    @Test func switchFirstThenDeleteAFixThenTheOriginal() {
        let d = Driver(ru: ["привет"])
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.switchTo(.en)
            d.backspace(7)
            d.type("ghbdtn ")
        }
        #expect(box.asked.count == 1)
        #expect(box.asked.first?.convert == false)
    }

    @Test func typingSomethingElseAfterDeletingAFixIsNormal() {
        let d = Driver(ru: ["привет", "мир"])
        d.type("ghbdtn ")
        d.backspace(7)
        d.type("мир ")
        #expect(d.screen == "мир ")
        d.switchTo(.en)
        d.type("vbh ")
        #expect(d.screen == "мир мир ")
    }
}

/// Review of key-position punctuation and Backspace-deletes.
@Suite struct PunctuationAndUndoReview {
    @Test func aTrailingCommaOrStopDoesNotMakeAnotherWord() {
        let d = Driver(ru: ["что", "чтоб", "да", "даю", "ну", "нуб"])
        d.type("xnj, ")
        d.switchTo(.en)
        d.type("lf. ")
        d.switchTo(.en)
        d.type("ye, ")
        #expect(d.screen == "что, да. ну, ")
    }

    @Test func retypingAQuotedOriginalIsKept() {
        let d = Driver(ru: ["привет"])
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        for _ in 0..<2 {
            d.switchTo(.en)
            d.screen = ""
            d.type("\"ghbdtn\" ")
            #expect(d.screen != "\"ghbdtn\" ")
            d.press(.deleteWord)
            d.screen = ""
            d.switchTo(.en)
            d.type("\"ghbdtn\" ")
            #expect(d.screen == "\"ghbdtn\" ")
        }
        #expect(asked.count == 1)
    }

    @Test func aDifferentWordAfterDeletingAFixIsNotARevert() {
        let d = Driver(ru: ["привет", "приветь"])
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ")
            d.backspace(2)
            d.type("ь")
            d.backspace(6)
            d.switchTo(.en)
            d.type("ghbdtm ")
        }
        #expect(asked.isEmpty)
    }

    @Test func backspaceThenHotkeyPutsAFixBackAndKeepsIt() {
        let d = Driver(ru: ["привет"])
        var asked: [RuleSuggestion] = []
        d.engine.onSuggest = { asked.append($0) }
        d.type("ghbdtn ")
        d.backspace(1)
        d.hotkey()
        #expect(d.screen == "ghbdtn")
        d.type(" ")
        #expect(d.screen == "ghbdtn ")
        #expect(asked.isEmpty)
        d.wait()
        d.type("ghbdtn ")
        d.backspace(1)
        d.hotkey()
        d.type(" ")
        #expect(d.screen == "ghbdtn ghbdtn ")
        #expect(asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en)])
    }
}

/// One-letter words fixed by hand ("z" -> "я", "f" -> "а") are offered too.
@Suite struct OneLetterFixes {
    final class Box { var asked: [RuleSuggestion] = [] }
    func watch(_ d: Driver) -> Box {
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return box
    }

    @Test func hotkeyOnZTwiceOffersIt() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("z ")
            d.hotkey()
        }
        #expect(box.asked == [RuleSuggestion(typed: "z", converted: "я", layout: .en, convert: true)])
    }

    @Test func capitalZAndRetypedF() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("Z ")
            d.hotkey()
        }
        #expect(box.asked.last == RuleSuggestion(typed: "Z", converted: "Я", layout: .en, convert: true))
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("f ")
            d.backspace(2)
            d.switchTo(.ru)
            d.type("а ")
        }
        #expect(box.asked.last == RuleSuggestion(typed: "f", converted: "а", layout: .en, convert: true))
    }

    @Test func theRuleThenConvertsTheLetter() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "z", convert: true))
        d.type("Z ")
        #expect(d.screen == "Я ")
    }

    @Test func realOneLetterWordsAreNotOffered() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("a ")          // English "a"
            d.hotkey()
            d.switchTo(.ru)
            d.type("я ")          // Russian "я"
            d.hotkey()
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aCommaFixedToBIsNotOffered() {
        // "," is "б": an always rule would eat every comma.
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type(", ")
            d.hotkey()
        }
        #expect(box.asked.isEmpty)
    }

    @Test func aPunctuationKeyAloneIsNotOffered() {
        let d = Driver()
        let box = watch(d)
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("! ")
            d.hotkey()
        }
        #expect(box.asked.isEmpty)
    }
}

/// Switching in the middle of a word, once its first letters can't start a
/// word in this layout but can in the other.
@Suite struct MidWord {
    final class Box { var asked: [RuleSuggestion] = [] }
    func make(en: Set<String> = [], ru: Set<String> = []) -> (Driver, Box) {
        let d = Driver(en: en, ru: ru)
        d.engine.midWord = true
        let box = Box()
        d.engine.onSuggest = { box.asked.append($0) }
        return (d, box)
    }

    @Test func switchesAfterThreeLetters() {
        let (d, _) = make(ru: ["привет"])
        d.type("gh", in: .en)
        #expect(d.screen == "gh")
        d.type("b", in: .en)
        #expect(d.screen == "при")
        #expect(d.layout == .ru)
        d.type("dtn ", in: .en)
        #expect(d.screen == "привет ")
    }

    @Test func englishTypedInRussian() {
        let (d, _) = make(en: ["hello"], ru: ["рудимент"])
        d.layout = .ru
        d.type("Руд", in: .ru)
        #expect(d.screen == "Руд")       // "руд" can start a Russian word
        d.type("д", in: .ru)
        #expect(d.screen == "Hell")
        d.type("o ", in: .en)
        #expect(d.screen == "Hello ")
        #expect(d.layout == .en)
    }

    @Test func offByDefault() {
        let d = Driver(ru: ["привет"])
        d.type("ghb")
        #expect(d.screen == "ghb")
    }

    @Test func notWhileTheLettersCanStartAWordHere() {
        let (d, _) = make(en: ["ghbx"], ru: ["привет"])
        d.type("ghb")
        #expect(d.screen == "ghb")
    }

    @Test func notWhenTheyStartNothingInTheOtherLayoutEither() {
        let (d, _) = make(ru: ["привет"])
        d.type("kube")
        #expect(d.screen == "kube")
    }

    @Test func aCommaAfterAWordIsNotALetter() {
        // "he," would be "руб", the start of "рубль".
        let (d, _) = make(ru: ["рубль"])
        d.type("he,")
        #expect(d.screen == "he,")
    }

    @Test func aShortWordBeforeGoesAlong() {
        let (d, _) = make(ru: ["привет"])
        d.type("z ghb", in: .en)
        #expect(d.screen == "я при")
        d.type("dtn ", in: .en)
        #expect(d.screen == "я привет ")
    }

    @Test func aLeadingBracketStays() {
        let (d, _) = make(ru: ["привет"])
        d.type("(ghb", in: .en)
        #expect(d.screen == "(при")
        d.type("dtn) ", in: .en)
        #expect(d.screen == "(привет) ")
    }

    @Test func notInsideAWordWeDidNotSeeStart() {
        let (d, _) = make(ru: ["привет"])
        d.screen = "abc"
        d.press(.reset)                 // a click into the middle of "abc"
        d.type("ghb")
        #expect(d.screen == "abcghb")
    }

    @Test func theFinishedWordCanPutItBack() {
        // The checker didn't offer "ghbxyz" as a completion but knows the word.
        let (d, _) = make(ru: ["привет"])
        (d.engine.dict as! Words).unlisted[.en] = ["ghbxyz"]
        d.type("ghb", in: .en)
        #expect(d.screen == "при")
        d.type("xyz ", in: .en)
        #expect(d.screen == "ghbxyz ")
        #expect(d.layout == .en)
    }

    @Test func hotkeyPutsItBackAndTheWordStaysAsTyped() {
        let (d, box) = make(ru: ["привет"])
        d.type("ghb", in: .en)
        d.hotkey()
        #expect(d.screen == "ghb")
        #expect(d.layout == .en)
        d.type("dtn ", in: .en)
        #expect(d.screen == "ghbdtn ")
        #expect(box.asked.isEmpty)
        // Second time: offer to stop changing the whole word.
        d.wait()
        d.type("ghb", in: .en)
        d.hotkey()
        d.type("dtn ", in: .en)
        #expect(d.screen == "ghbdtn ghbdtn ")
        #expect(box.asked == [RuleSuggestion(typed: "ghbdtn", converted: "привет", layout: .en)])
        // With that rule, it is left alone from the first letters.
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn"))
        d.wait()
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "ghbdtn ghbdtn ghbdtn ")
    }

    @Test func hotkeyAfterTheWordPutsItBackToo() {
        let (d, box) = make(ru: ["привет"])
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghbdtn ", in: .en)
            #expect(d.screen.hasSuffix("привет "))
            d.wait()
            d.hotkey()
            #expect(d.screen.hasSuffix("ghbdtn "))
        }
        #expect(box.asked.count == 1)
    }

    @Test func backspaceBelowTheSwitchAndOn() {
        let (d, _) = make(ru: ["привет", "пример"])
        d.type("ghbd", in: .en)
        #expect(d.screen == "прив")
        d.backspace(1)
        d.type("vth ", in: .en)
        #expect(d.screen == "пример ")
    }

    @Test func returnKeepsIt() {
        let (d, _) = make(ru: ["привет"])
        d.type("ghbdtn", in: .en)
        d.press(.enter)
        #expect(d.screen == "привет\n")
    }

    @Test func notWhenAutoSwitchingIsOffHere() {
        let (d, _) = make(ru: ["привет"])
        d.auto = false
        d.type("ghb")
        #expect(d.screen == "ghb")
    }

    @Test func capsAndOddCase() {
        let (d, _) = make(ru: ["привет"])
        d.type("Ghb", in: .en)
        #expect(d.screen == "При")
        d.switchTo(.en)
        d.type("dtn gHB", in: .en)
        #expect(d.screen.hasSuffix("gHB"))
    }

    @Test func retypingTheOriginalOfADeletedFixIsLeftAlone() {
        let (d, box) = make(ru: ["привет"])
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "привет ")
        d.backspace(7)
        d.switchTo(.en)
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "ghbdtn ")
        d.wait()
        d.type("ghbdtn ", in: .en)
        d.press(.deleteWord)
        d.switchTo(.en)
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "ghbdtn ghbdtn ")
        #expect(box.asked.count == 1)
    }

    @Test func aCommaKeyAfterTheSwitchedWordIsAComma() {
        let (d, _) = make(ru: ["привет", "что", "чтоб"])
        d.type("ghbdtn, ", in: .en)
        #expect(d.screen == "привет, ")
        // A real word with that letter stays a word: the keys now type Russian.
        d.switchTo(.en)
        d.type("xnj, ", in: .en)
        #expect(d.screen == "привет, чтоб ")
    }

    @Test func aDigitPutsTheWordBack() {
        let (d, _) = make(ru: ["привет"])
        d.type("ghbdtn1 ", in: .en)
        #expect(d.screen == "ghbdtn1 ")
        #expect(d.layout == .en)
    }

    // Review of mid-word switching.

    @Test func aRussianWordStartingWithAPunctuationKey() {
        let (d, _) = make(ru: ["хорошо", "этого", "жизнь"])
        d.type("[jhj", in: .en)
        #expect(d.screen == "хоро")
        d.type("ij ", in: .en)
        #expect(d.screen == "хорошо ")
        d.switchTo(.en)
        d.type("'njuj ", in: .en)
        d.switchTo(.en)
        d.type(";bpym ", in: .en)
        #expect(d.screen == "хорошо этого жизнь ")
    }

    @Test func aWordInNeitherLayoutGoesBack() {
        let (d, _) = make(ru: ["лгите"])
        d.type("kub", in: .en)
        #expect(d.screen == "лги")
        d.type("ectl ", in: .en)
        #expect(d.screen == "kubectl ")
        #expect(d.layout == .en)
    }

    @Test func hotkeyPutsTheCarriedWordBackToo() {
        let (d, box) = make(ru: ["привет"])
        d.type("z ghb", in: .en)
        #expect(d.screen == "я при")
        d.hotkey()
        #expect(d.screen == "z ghb")
        d.type("dtn ", in: .en)
        #expect(d.screen == "z ghbdtn ")
        #expect(box.asked.isEmpty)
    }

    @Test func erasingAMidWordFixAndRetypingKeepsIt() {
        let (d, box) = make(ru: ["привет"])
        for round in 0..<2 {
            d.switchTo(.en)
            d.type("ghbd", in: .en)
            #expect(d.screen.hasSuffix("прив"))
            d.press(.deleteWord)
            d.switchTo(.en)
            d.type("ghbd", in: .en)
            #expect(d.screen.hasSuffix("ghbd"))
            d.type("tn ", in: .en)
            #expect(d.screen.hasSuffix("ghbdtn "))
            #expect(box.asked.count == round)
        }
    }

    @Test func backspacingAMidWordFixAndRetypingKeepsIt() {
        let (d, _) = make(ru: ["привет"])
        d.type("ghbdtn", in: .en)
        d.backspace(6)
        d.switchTo(.en)
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "ghbdtn ")
    }

    @Test func returnAfterAMidWordWordStartsTheNextLineSure() {
        let (d, _) = make(en: ["hello"], ru: ["привет"])
        var asks = 0
        d.engine.isGlued = { _ in asks += 1; return false }
        d.press(.reset)
        d.type("ghbdtn", in: .en)
        d.press(.enter)
        #expect(asks == 1)
        // Still in Russian: the next line's English word switches without asking.
        d.type("hello ", in: .en)
        #expect(d.screen == "привет\nhello ")
        #expect(asks == 1)
    }

    @Test func hotkeyTwiceIsNotAPutBack() {
        let (d, box) = make(ru: ["привет"])
        for _ in 0..<2 {
            d.switchTo(.en)
            d.type("ghb", in: .en)
            d.hotkey()
            d.hotkey()
            d.type("dtn ", in: .en)
            #expect(d.screen.hasSuffix("привет "))
        }
        #expect(box.asked.isEmpty)
    }

    @Test func tabOrAnArrowEndsTheWordToo() {
        let (d, _) = make(ru: ["лгите"])
        d.type("kub", in: .en)
        #expect(d.screen == "лги")
        d.type("ectl", in: .en)
        #expect(d.press(.reset) != .pass)     // put back, then the key goes on
        #expect(d.screen == "kubectl")
        #expect(d.layout == .en)
    }

    @Test func aKeptWordStaysWhenTabEndsIt() {
        let (d, _) = make(ru: ["привет"])
        d.type("ghbdtn", in: .en)
        #expect(d.press(.reset) == .pass)
        #expect(d.screen == "привет")
    }

    @Test func aVeryLongTokenGoesBack() {
        let (d, _) = make(ru: ["пшено"])
        d.type("git" + String(repeating: "x", count: 40), in: .en)
        #expect(d.screen == "git" + String(repeating: "x", count: 40))
        #expect(d.layout == .en)
    }

    @Test func aWordAsTypedGoesBack() {
        // The checker doesn't complete "byr" in English, but "byre" is a word.
        let (d, _) = make(ru: ["инку"])
        (d.engine.dict as! Words).unlisted[.en] = ["byre"]
        d.type("byre ", in: .en)
        #expect(d.screen == "byre ")
    }

    @Test func anUnknownWordKeepsTheReadingThatLooksLikeALanguage() {
        // Typed with Russian on: "Кфы" can't start a Russian word, "Ras" can
        // start an English one. "Raskladka" is in no dictionary, but its letter
        // pairs are ordinary English and "Кфылдфвлф"'s are not: it stays English.
        let (d, _) = make(en: ["rascal"])
        d.layout = .ru
        d.type("Кфы", in: .ru)
        #expect(d.screen == "Ras")
        d.type("kladka ", in: .en)
        #expect(d.screen == "Raskladka ")
        #expect(d.layout == .en)
    }

    @Test func aRussianTypoTypedOnEnglishStaysRussian() {
        let (d, _) = make(ru: ["привет"])
        d.type("ghbdnt ", in: .en)       // привет with a typo
        #expect(d.screen == "привте ")
    }

    @Test func lettersThatLookLikeTheirOwnLanguageWait() {
        // "git" is fine English letters; "пше" is not better Russian.
        let (d, _) = make(ru: ["пшено"])
        d.type("git", in: .en)
        #expect(d.screen == "git")
    }

    @Test func shortTokensAndNamesGoBack() {
        let (d, _) = make(ru: ["оценка", "ярус"])
        d.type("jwt ", in: .en)
        d.switchTo(.en)
        d.type("Zhenya ", in: .en)
        #expect(d.screen == "jwt Zhenya ")
    }
}

/// "@yef" in Slack: "@" types a quote in Russian, but in English it starts a name.
@Suite struct Mentions {
    func make(en: Set<String> = [], ru: Set<String> = []) -> Driver {
        let d = Driver(en: en, ru: ru)
        d.engine.midWord = true
        return d
    }

    @Test func aMentionIsNotSwitchedMidWord() {
        let d = make(ru: ["нуар"])
        d.type("@yef", in: .en)
        #expect(d.screen == "@yef")
        #expect(d.layout == .en)
        d.type("yef", in: .en)
        #expect(d.screen == "@yefyef")
    }

    @Test func aShortMentionSurvivesSpaceAndReturn() {
        // "ye" alone is "ну"; after "@" it is the start of a name.
        let d = make(ru: ["ну"])
        d.type("@ye ", in: .en)
        #expect(d.screen == "@ye ")
        let e = make(ru: ["ну"])
        e.type("@ye", in: .en)
        #expect(e.press(.enter) == .pass)
        #expect(e.screen == "@ye\n")
    }

    @Test func aChannelOrABracketedMentionStays() {
        let d = make(ru: ["нуар", "привет"])
        d.type("#ghbdtn (@ghbdtn ", in: .en)
        #expect(d.screen == "#ghbdtn (@ghbdtn ")
        #expect(d.layout == .en)
    }

    @Test func theWordAfterAMentionStillSwitches() {
        let d = make(ru: ["привет"])
        d.type("@yef ghb", in: .en)
        #expect(d.screen == "@yef при")
    }

    @Test func aWordInQuotesTypedOnEnglishStillConverts() {
        let d = make(ru: ["привет"])
        d.type("@ghbdtn@ ", in: .en)
        #expect(d.screen == "\"привет\" ")
    }

    @Test func aQuoteTypedOnRussianStillBecomesAMention() {
        let d = make(en: ["hello"])
        d.layout = .ru
        d.type("\"руд")
        #expect(d.screen == "@hel")
    }

    @Test func theHotkeyStillConvertsAMention() {
        let d = make(ru: ["привет"])
        d.type("@ghbdtn", in: .en)
        d.hotkey()
        #expect(d.screen == "\"привет")
    }

    @Test func aMentionBeatsAnAlwaysRule() {
        let d = make()
        d.engine.addRule(ExceptionRule(.exact, "yef", convert: true))
        d.type("@yef ", in: .en)
        #expect(d.screen == "@yef ")
    }

    @Test func convertingAMentionByHandOffersNoRule() {
        // The rule would never fire on "@yef", only on a plain "yef".
        let d = make()
        var asked = 0
        d.engine.onSuggest = { _ in asked += 1 }
        for _ in 0..<3 {
            d.switchTo(.en)
            d.type("@yef")
            d.hotkey()
            d.type(" ")
        }
        #expect(asked == 0)
    }
}

/// One rule per word: adding it again changes the answer instead of stacking.
@Suite struct RuleConflicts {
    @Test func aNewRuleForTheSameLettersReplacesEveryOldOne() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "yef"))
        d.engine.addRule(ExceptionRule(.prefix, "yef"))
        #expect(d.engine.rules == [ExceptionRule(.prefix, "yef")])
        d.engine.addRule(ExceptionRule(.exact, "yef", convert: true))
        #expect(d.engine.rules == [ExceptionRule(.exact, "yef", convert: true)])
    }

    @Test func savedDuplicatesAreCleanedUpAndTheLastOneStays() {
        let e = Engine(keyMap: Fixture.keyMap, dict: Words(), rules: [
            ExceptionRule(.exact, "yef"), ExceptionRule(.exact, "z", convert: true),
            ExceptionRule(.contains, "yef", convert: true),
        ])
        #expect(e.rules == [ExceptionRule(.exact, "z", convert: true), ExceptionRule(.contains, "yef", convert: true)])
    }

    @Test func alwaysBothWaysIsOneRule() {
        // "о" -> "j" and "j" -> "о" at once would swap the letter back and forth.
        let d = Driver()
        d.engine.addRule(ExceptionRule(.exact, "о", convert: true))
        d.engine.addRule(ExceptionRule(.exact, "j", convert: true))
        #expect(d.engine.rules == [ExceptionRule(.exact, "j", convert: true)])
    }

    @Test func anExactRuleBeatsABroaderOne() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.prefix, "ghb"))
        d.engine.addRule(ExceptionRule(.exact, "ghbdtn", convert: true))
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "привет ")
        let e = Driver()
        e.engine.addRule(ExceptionRule(.exact, "ghbdtn"))
        e.engine.addRule(ExceptionRule(.prefix, "ghb", convert: true))
        e.type("ghbdtn ", in: .en)
        #expect(e.screen == "ghbdtn ")
    }

    @Test func amongBroadRulesTheNewestWins() {
        let d = Driver()
        d.engine.addRule(ExceptionRule(.contains, "bdt"))
        d.engine.addRule(ExceptionRule(.prefix, "ghb", convert: true))
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "привет ")
    }

    @Test func aRuleWithPunctuationMatchesTheTokenAsTyped() {
        // "Never switch words starting with /" used to be saved and never match.
        let d = Driver(ru: ["привет"])
        d.engine.midWord = true
        d.engine.addRule(ExceptionRule(.prefix, "/"))
        d.type("/ghbdtn ", in: .en)
        #expect(d.screen == "/ghbdtn ")
    }
}

@Suite struct OneLetterReview {
    @Test func aRunOfOneLetterWordsGoesAlongTogether() {
        for mid in [false, true] {
            let d = Driver(ru: ["тебя"])
            d.engine.midWord = mid
            d.type("b z nt,z ", in: .en)
            #expect(d.screen == "и я тебя ")
        }
    }

    @Test func aRealWordStopsTheRun() {
        let d = Driver(en: ["plan"], ru: ["тебя"])
        d.type("plan b z nt,z ", in: .en)
        #expect(d.screen == "plan и я тебя ")
        let e = Driver(ru: ["тебя"])
        e.type("a z nt,z ", in: .en)
        #expect(e.screen == "a я тебя ")
    }

    @Test func undoingARunPutsAllOfItBack() {
        for mid in [false, true] {
            let d = Driver(ru: ["тебя"])
            d.engine.midWord = mid
            d.type("b z nt,z ", in: .en)
            d.hotkey()
            #expect(d.screen == "b z nt,z ")
        }
    }
}

@Suite struct MentionsLostContext {
    func make(en: Set<String> = [], ru: Set<String> = []) -> Driver {
        let d = Driver(en: en, ru: ru)
        d.engine.midWord = true
        return d
    }

    @Test func aLateLayoutNoticeDoesNotForgetTheAt() {
        // Switched to English by hand, "@" typed before macOS's notice arrives.
        let d = make(ru: ["нуар"])
        d.type("@", in: .en)
        d.engine.inputSourceChanged(to: .en, now: d.now)
        d.type("yef", in: .en)
        #expect(d.screen == "@yef")
    }

    @Test func anAtReadInTheOldLayoutStillCounts() {
        // The layout is still reported as Russian for the first key.
        let d = make(ru: ["нуар"])
        d.layout = .ru
        d.press(Fixture.keys("@", in: .en)[0])
        d.layout = .en
        d.type("yef", in: .en)
        #expect(d.screen.hasSuffix("yef"))
        #expect(d.layout == .en)
    }

    @Test func aNameAfterAClickBehindTheAtStays() {
        let d = make(ru: ["нуар"])
        d.type("@", in: .en)
        d.press(.reset)
        d.type("yef", in: .en)
        #expect(d.screen == "@yef")
    }

    @Test func aMentionTypedOnRussianStaysAMention() {
        // "Егор" is in no English dictionary; it must not go back to a quote.
        let d = make(en: ["hello"])
        d.layout = .ru
        d.type("\"рудя")
        d.press(.enter)
        #expect(d.screen == "@helz\n")
    }

    @Test func anAtInTheMiddlePutsAnAddressBackAtOnce() {
        let d = make(ru: ["нуар"])
        d.type("yef", in: .en)
        #expect(d.screen == "нуа")
        d.press(Fixture.keys("@", in: .en)[0])
        #expect(d.screen == "yef@")
        #expect(d.layout == .en)
        d.type("vfbk ", in: .en)
        #expect(d.screen == "yef@vfbk ")
    }

    @Test func aClosingQuoteAfterARealWordStays() {
        let d = make(ru: ["привет"])
        d.type("ghbdtn", in: .en)
        d.press(Fixture.keys("@", in: .en)[0])
        #expect(d.screen == "привет\"")
    }

    @Test func theLettersAfterAHeldKeyAreLeftAlone() {
        let d = make(ru: ["нуар"])
        d.press(.held)
        d.type("yef", in: .en)
        #expect(d.screen == "yef")
        d.type(" yef", in: .en)
        #expect(d.screen == "yef нуа")
    }
}

@Suite struct RuleEntry {
    @Test func enteringTheWantedWordStoresWhatIsTyped() {
        let d = Driver(en: ["hello"], ru: ["привет"])
        #expect(d.engine.alwaysText("о") == "j")
        #expect(d.engine.alwaysText("привет") == "ghbdtn")
        #expect(d.engine.alwaysText("ghbdtn") == "ghbdtn")
        #expect(d.engine.alwaysText("n/t") == "n/t")
        #expect(d.engine.flip("n/t") == "т.е")
    }
}

@Suite struct FullReview {
    func make(en: Set<String> = [], ru: Set<String> = []) -> Driver {
        let d = Driver(en: en, ru: ru)
        d.engine.midWord = true
        return d
    }

    @Test func aShortWordPutBackByHandStaysPutBack() {
        let d = Driver(ru: ["привет"])
        d.engine.addRule(ExceptionRule(.exact, "j", convert: true))
        d.type("j ", in: .en)
        #expect(d.screen == "о ")
        d.hotkey()
        #expect(d.screen == "j ")
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "j привет ")
    }

    @Test func aMentionErasedByWordAndRetypedStays() {
        // ⌥⌫ removes "yef" and leaves the "@"; the app may not say what is there.
        let d = make(ru: ["нуар", "привет"])
        d.engine.isGlued = { _ in nil }
        d.type("@yef", in: .en)
        d.engine.keyDown(.deleteWord, layout: .en, autoAllowed: true, now: d.now)
        d.screen = "@"
        d.type("yef", in: .en)
        #expect(d.screen == "@yef")
        d.type(" ", in: .en)
        d.type("ghbdtn ", in: .en)       // only that word
        #expect(d.screen == "@yef привет ")
    }

    @Test func aBracketDoesNotStopTheShortWord() {
        let d = make(ru: ["привет"])
        d.type("z (ghbdtn ", in: .en)
        #expect(d.screen == "я (привет ")
    }

    @Test func aClosingQuoteKeepsALongRussianWordNoDictionaryHas() {
        let d = make(ru: ["приветствие"])
        d.type("ghbdtnbrb", in: .en)
        d.press(Fixture.keys("@", in: .en)[0])
        #expect(d.screen == "приветики\"")
    }

    @Test func alwaysTextNeverStoresAWordTypedOnPurpose() {
        let d = Driver()
        #expect(d.engine.alwaysText("vs") == "vs")
        #expect(d.engine.alwaysText("мы") == "vs")
        // Not in the dictionary, or only a beginning: the letter pairs decide.
        #expect(d.engine.alwaysText("кубер") == "re,th")
        #expect(d.engine.alwaysText("прив") == "ghbd")
        #expect(d.engine.alwaysText("ghbd") == "ghbd")
    }

    @Test func backspaceAfterAHeldKeyStillWaitsForSpace() {
        let d = make(ru: ["привет"])
        d.engine.isGlued = { _ in nil }
        d.type("abc", in: .en)
        d.press(.held)
        d.backspace(1)
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "abghbdtn ")
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "abghbdtn привет ")
    }

    @Test func reopeningAShortWordKeepsTheOneBeforeIt() {
        let d = Driver(ru: ["тебя"])
        d.type("b z ", in: .en)
        d.backspace(1)
        d.type(" nt,z ", in: .en)
        #expect(d.screen == "и я тебя ")
    }

    @Test func reopenedPunctuationIsNotReadAgain() {
        let d = Driver(ru: ["привет"])
        d.type("& ", in: .en)
        d.backspace(1)
        d.layout = .ru
        d.type("привет", in: .ru)
        d.hotkey()
        #expect(d.screen.hasPrefix("&"))
    }

    @Test func aShortWordRetypedAsItWasStaysToo() {
        let d = Driver(ru: ["привет"])
        d.type("lf ", in: .en)
        #expect(d.screen == "да ")
        d.backspace(3)
        d.switchTo(.en)
        d.type("lf ghbdtn ", in: .en)
        #expect(d.screen == "lf привет ")
    }

    @Test func erasingALoneAtForgetsIt() {
        let d = Driver(ru: ["привет"])
        d.type("@", in: .en)
        d.press(.deleteWord)
        d.type("ghbdtn ", in: .en)
        #expect(d.screen == "привет ")
    }

    @Test func atMostThreeShortWordsGoAlong() {
        let d = Driver(ru: ["тебя"])
        d.type("c f b z nt,z ", in: .en)
        #expect(d.screen == "c а и я тебя ")
    }
}

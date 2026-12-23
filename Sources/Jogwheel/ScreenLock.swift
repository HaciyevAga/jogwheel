import CommonCrypto
import LocalAuthentication
import Observation
import SwiftUI

/// Extras > Screen Lock (p. 43, 44): four digits that keep others from using the player. The Mac's password or Touch ID opens it too.
@Observable final class ScreenLock {
    /// What a combination is being entered for.
    nonisolated enum Step: Hashable, Sendable {
        case new, confirm([Int]), check, unlock
        var title: String {
            switch self {
            case .new: "New Combination"
            case .confirm: "Confirm Combination"
            case .check, .unlock: "Enter Combination"
            }
        }
        /// Only an existing combination can be forgotten.
        var isOld: Bool { self == .check || self == .unlock }
    }

    /// Survives a restart, or quitting would be a way around it.
    private(set) var isLocked = UserDefaults.standard.bool(forKey: "screenLocked") && UserDefaults.standard.data(forKey: "combination") != nil {
        didSet { UserDefaults.standard.set(isLocked, forKey: "screenLocked") }
    }
    /// A salt and the scrambled digits.
    // ponytail: four digits can be guessed by any program that can read this file. The lock is for people, and the slow hash keeps a PIN used elsewhere out of plain sight.
    private var secret = UserDefaults.standard.data(forKey: "combination") { didSet { UserDefaults.standard.set(secret, forKey: "combination") } }
    var isSet: Bool { secret != nil }

    private(set) var digits = [0, 0, 0, 0]
    private(set) var place = 0
    private(set) var problem: String?
    /// While locked: the digits, rather than the picture of the lock.
    var isEntering = false

    /// macOS shows its own window for this, and says only yes or no.
    @ObservationIgnored var askMac: () async -> Bool = {
        await withCheckedContinuation { done in
            LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "unlock the player") { allowed, _ in done.resume(returning: allowed) }
        }
    }

    func start(problem: String? = nil) { digits = [0, 0, 0, 0]; place = 0; self.problem = problem }
    func turn(_ steps: Int) { digits[place] = ((digits[place] + steps) % 10 + 10) % 10; problem = nil }
    func move(_ by: Int) { place = max(0, min(3, place + by)) }

    func set(_ digits: [Int]) {
        let salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        secret = salt + Self.scramble(digits, salt)
    }
    func isRight(_ digits: [Int]) -> Bool { secret.map { $0.dropFirst(16) == Self.scramble(digits, Data($0.prefix(16))) } ?? false }

    func lock() { guard isSet else { return }; start(); isEntering = false; isLocked = true }
    func unlock() { start(); isEntering = false; isLocked = false }

    private static func scramble(_ digits: [Int], _ salt: Data) -> Data {
        let text = digits.map(String.init).joined()
        var key = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), text, text.utf8.count, [UInt8](salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 100_000, &key, key.count)
        return Data(key)
    }
}

struct CombinationView: View {
    let model: PlayerModel, step: ScreenLock.Step

    var body: some View {
        let lock = model.extras.lock
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                ForEach(0..<4, id: \.self) { i in DigitBox(model: model, text: "\(lock.digits[i])", width: 34, isOn: i == lock.place) }
            }
            Group {
                if let problem = lock.problem { model.label(problem, 11) }
                if step.isOld { model.label("Forgot it? Press Play to use Touch ID or your Mac password.", 11).onTapGesture { model.press(.playPause) } }
                else if lock.problem == nil { model.label(step == .new ? "Turn the wheel, then press the centre button." : "Enter the same digits again.", 11) }
            }
            .foregroundStyle(ScreenColor.quietText).multilineTextAlignment(.center).padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Hides everything until the player is unlocked.
struct LockedView: View {
    let model: PlayerModel

    var body: some View {
        if model.extras.lock.isEntering { CombinationView(model: model, step: .unlock) } else {
            VStack(spacing: 12) {
                Image(systemName: "lock.fill").font(.system(size: 62)).foregroundStyle(LinearGradient(colors: ScreenColor.lock, startPoint: .top, endPoint: .bottom))
                model.label("Press the centre button", 11).foregroundStyle(ScreenColor.quietText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .onTapGesture { model.press(.select) }
        }
    }
}

extension PlayerModel {
    /// Without a combination there is nothing to choose yet, so it asks for one.
    func openScreenLock() {
        open(.extra(.screenLock))
        if !extras.lock.isSet { enterCombination(.new) }
    }
    private func enterCombination(_ step: ScreenLock.Step) { extras.lock.start(); open(.extra(.combination(step))) }

    func lockRows() -> [Row] {
        let lock = extras.lock
        guard lock.isSet else { return [Row(title: "Set Combination", opens: true) { [self] in enterCombination(.new) }] }
        return [Row(title: "Lock") { lock.lock() }, Row(title: "Reset", opens: true) { [self] in enterCombination(.check) }]
    }

    /// While the screen is locked, every button ends here.
    func lockTakes(_ button: WheelButton) -> Bool {
        let lock = extras.lock
        guard lock.isLocked else { return false }
        if lock.isEntering {
            if !combinationTakes(button, .unlock) { lock.isEntering = false }
        } else if button == .select { lock.start(); lock.isEntering = true }
        return true
    }
    /// Says whether anything moved, or nil if the screen isn't locked.
    func lockTurns(_ steps: Int) -> Bool? {
        guard extras.lock.isLocked else { return nil }
        if extras.lock.isEntering { extras.lock.turn(steps) }
        return extras.lock.isEntering
    }

    func combinationTakes(_ button: WheelButton, _ step: ScreenLock.Step) -> Bool {
        let lock = extras.lock
        switch button {
        case .menu: return false
        case .next: lock.move(1)
        case .previous: lock.move(-1)
        case .playPause: if step.isOld { Task { if await lock.askMac() { pass(step) } } }
        case .select where lock.place < 3: lock.move(1)
        case .select:
            let digits = lock.digits
            switch step {
            case .new: enterCombination(.confirm(digits))
            case .confirm(let first):
                guard digits == first else { lock.start(problem: "That wasn't the same. Try again."); break }
                lock.set(digits)
                back(to: .extra(.screenLock))
                move(to: 0)  // Lock
            case .check, .unlock: if lock.isRight(digits) { pass(step) } else { lock.start(problem: "Wrong combination. Try again.") }
            }
        }
        return true
    }
    private func pass(_ step: ScreenLock.Step) {
        if step == .unlock { extras.lock.unlock() } else if path.screen == .extra(.combination(step)) { enterCombination(.new) }
    }
}

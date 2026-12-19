import SwiftUI
import AVFoundation
import AudioToolbox
import UIKit

// MARK: - Chess rules and position

private enum ChessColor: Int, Hashable, Sendable { case white = 1, black = -1; var opposite: ChessColor { self == .white ? .black : .white } }
private enum ChessKind: String, Sendable { case king, queen, rook, bishop, knight, pawn
    var value: Int { switch self { case .king: 20000; case .queen: 900; case .rook: 500; case .bishop: 330; case .knight: 320; case .pawn: 100 } }
}
private struct ChessPiece: Equatable, Sendable { var kind: ChessKind; var color: ChessColor
    var symbol: String {
        switch (color, kind) {
        case (.white,.king): "♔"; case (.white,.queen): "♕"; case (.white,.rook): "♖"; case (.white,.bishop): "♗"; case (.white,.knight): "♘"; case (.white,.pawn): "♙"
        case (.black,.king): "♚"; case (.black,.queen): "♛"; case (.black,.rook): "♜"; case (.black,.bishop): "♝"; case (.black,.knight): "♞"; case (.black,.pawn): "♟︎"
        }
    }
}
private struct ChessMove: Equatable, Hashable, Sendable { var from: Int; var to: Int; var promotion: ChessKind? = nil; var enPassant = false; var castle = false }
private struct ChessPosition: Equatable, Sendable {
    var board: [ChessPiece?]
    var turn: ChessColor = .white
    var wk = true, wq = true, bk = true, bq = true
    var enPassant: Int? = nil
    var halfmove = 0
    var fullmove = 1
    static let initial: ChessPosition = {
        var b = Array<ChessPiece?>(repeating: nil, count: 64)
        let back: [ChessKind] = [.rook,.knight,.bishop,.queen,.king,.bishop,.knight,.rook]
        for file in 0..<8 { b[file] = ChessPiece(kind: back[file], color: .black); b[8+file] = ChessPiece(kind: .pawn, color: .black); b[48+file] = ChessPiece(kind: .pawn, color: .white); b[56+file] = ChessPiece(kind: back[file], color: .white) }
        return ChessPosition(board: b)
    }()
    func piece(at i: Int) -> ChessPiece? { (0..<64).contains(i) ? board[i] : nil }
    func kingSquare(_ color: ChessColor) -> Int? { board.firstIndex(where: { $0 == ChessPiece(kind: .king, color: color) }) }
    func isAttacked(_ target: Int, by color: ChessColor) -> Bool {
        let tr = target / 8, tf = target % 8
        for from in 0..<64 {
            guard let p = board[from], p.color == color else { continue }
            let r = from / 8, f = from % 8, dr = tr-r, df = tf-f
            switch p.kind {
            case .pawn:
                let step = color == .white ? -1 : 1
                if dr == step && abs(df) == 1 { return true }
            case .knight:
                if (abs(dr)==2 && abs(df)==1) || (abs(dr)==1 && abs(df)==2) { return true }
            case .king:
                if max(abs(dr),abs(df)) == 1 { return true }
            case .bishop, .rook, .queen:
                let diagonal = abs(dr)==abs(df) && dr != 0
                let straight = (dr==0) != (df==0)
                let allowed = p.kind == .queen || (p.kind == .bishop && diagonal) || (p.kind == .rook && straight)
                if allowed {
                    let sr = dr == 0 ? 0 : (dr > 0 ? 1 : -1), sf = df == 0 ? 0 : (df > 0 ? 1 : -1)
                    var rr = r+sr, ff = f+sf, clear = true
                    while rr != tr || ff != tf { if board[rr*8+ff] != nil { clear = false; break }; rr += sr; ff += sf }
                    if clear { return true }
                }
            }
        }
        return false
    }
    func inCheck(_ color: ChessColor) -> Bool { guard let k = kingSquare(color) else { return true }; return isAttacked(k, by: color.opposite) }
    func pseudoMoves() -> [ChessMove] {
        var result: [ChessMove] = []
        func add(_ from: Int, _ to: Int, promotion: ChessKind? = nil, ep: Bool = false, castle: Bool = false) {
            guard (0..<64).contains(to), board[to]?.color != turn else { return }
            if board[to]?.kind == .king { return }
            result.append(ChessMove(from: from, to: to, promotion: promotion, enPassant: ep, castle: castle))
        }
        for from in 0..<64 {
            guard let p = board[from], p.color == turn else { continue }
            let r = from/8, f = from%8
            switch p.kind {
            case .pawn:
                let step = turn == .white ? -1 : 1, start = turn == .white ? 6 : 1, last = turn == .white ? 0 : 7
                let nr = r+step
                if (0..<8).contains(nr), board[nr*8+f] == nil {
                    if nr == last { for k in [ChessKind.queen,.rook,.bishop,.knight] { add(from,nr*8+f,promotion:k) } } else { add(from,nr*8+f); if r == start && board[(r+2*step)*8+f] == nil { add(from,(r+2*step)*8+f) } }
                }
                for df in [-1,1] { let nf=f+df, rr=r+step; guard (0..<8).contains(nf),(0..<8).contains(rr) else { continue }; let to=rr*8+nf
                    if board[to]?.color == turn.opposite { if rr == last { for k in [ChessKind.queen,.rook,.bishop,.knight] { add(from,to,promotion:k) } } else { add(from,to) } }
                    else if enPassant == to { add(from,to,ep:true) }
                }
            case .knight:
                for (dr,df) in [(2,1),(2,-1),(-2,1),(-2,-1),(1,2),(1,-2),(-1,2),(-1,-2)] { let rr=r+dr,ff=f+df; if (0..<8).contains(rr),(0..<8).contains(ff) { add(from,rr*8+ff) } }
            case .king:
                for dr in -1...1 { for df in -1...1 where dr != 0 || df != 0 { let rr=r+dr,ff=f+df; if (0..<8).contains(rr),(0..<8).contains(ff) { add(from,rr*8+ff) } } }
                let home = turn == .white ? 60 : 4, rights = turn == .white ? (wk,wq) : (bk,bq)
                if from == home && !inCheck(turn) {
                    if rights.0 && board[home+1] == nil && board[home+2] == nil && board[home+3] == ChessPiece(kind:.rook,color:turn) && !isAttacked(home+1,by:turn.opposite) && !isAttacked(home+2,by:turn.opposite) { add(from,home+2,castle:true) }
                    if rights.1 && board[home-1] == nil && board[home-2] == nil && board[home-3] == nil && board[home-4] == ChessPiece(kind:.rook,color:turn) && !isAttacked(home-1,by:turn.opposite) && !isAttacked(home-2,by:turn.opposite) { add(from,home-2,castle:true) }
                }
            case .bishop, .rook, .queen:
                var dirs: [(Int,Int)] = []
                if p.kind != .rook { dirs += [(1,1),(1,-1),(-1,1),(-1,-1)] }
                if p.kind != .bishop { dirs += [(1,0),(-1,0),(0,1),(0,-1)] }
                for (dr,df) in dirs { var rr=r+dr,ff=f+df; while (0..<8).contains(rr),(0..<8).contains(ff) { let to=rr*8+ff; if board[to]?.color == turn { break }; add(from,to); if board[to] != nil { break }; rr += dr; ff += df } }
            }
        }
        return result
    }
    func legalMoves() -> [ChessMove] { pseudoMoves().filter { !applying($0).inCheck(turn) } }
    func applying(_ m: ChessMove) -> ChessPosition {
        var p = self, moving = p.board[m.from]
        let captured = p.board[m.to]
        p.board[m.from] = nil
        if m.enPassant { p.board[m.to + (turn == .white ? 8 : -8)] = nil }
        if m.castle {
            let rookFrom = m.to > m.from ? m.from+3 : m.from-4, rookTo = m.to > m.from ? m.from+1 : m.from-1
            p.board[rookTo] = p.board[rookFrom]; p.board[rookFrom] = nil
        }
        if let promotion = m.promotion, let piece = moving { moving = ChessPiece(kind:promotion,color:piece.color) }
        p.board[m.to] = moving
        if moving?.kind == .king { if turn == .white { p.wk=false; p.wq=false } else { p.bk=false; p.bq=false } }
        if m.from == 63 || m.to == 63 { p.wk=false }; if m.from == 56 || m.to == 56 { p.wq=false }
        if m.from == 7 || m.to == 7 { p.bk=false }; if m.from == 0 || m.to == 0 { p.bq=false }
        p.enPassant = moving?.kind == .pawn && abs(m.to-m.from) == 16 ? (m.to+m.from)/2 : nil
        p.halfmove = moving?.kind == .pawn || captured != nil || m.enPassant ? 0 : halfmove+1
        if turn == .black { p.fullmove += 1 }
        p.turn = turn.opposite
        return p
    }
    var status: String {
        let moves = legalMoves()
        if moves.isEmpty { return inCheck(turn) ? (turn == .white ? "Мат. Победили чёрные" : "Мат. Победили белые") : "Пат — ничья" }
        if halfmove >= 100 { return "Ничья по правилу 50 ходов" }
        return inCheck(turn) ? "Шах! Ход \(turn == .white ? "белых" : "чёрных")" : "Ход \(turn == .white ? "белых" : "чёрных")"
    }
}

// MARK: - Compact chess engine

private enum ChessEngine {
    static func bestMove(in position: ChessPosition, level: Int) -> ChessMove? {
        let moves = position.legalMoves()
        guard !moves.isEmpty else { return nil }
        if level == 1 { return moves.randomElement() }
        let depth = level <= 3 ? 1 : level <= 5 ? 2 : level <= 7 ? 3 : 4
        let budget = [0,80,180,350,700,1400,3000,6500,12000,22000,35000][level]
        var scored: [(ChessMove,Int)] = [], nodes = 0
        for move in ordered(moves, in: position) {
            let next = position.applying(move)
            let score = -search(next, depth: depth-1, alpha: -30000, beta: 30000, nodes: &nodes, budget: budget)
            scored.append((move,score))
            if nodes >= budget { break }
        }
        scored.sort { $0.1 > $1.1 }
        guard let best = scored.first else { return moves.randomElement() }
        if level <= 3, scored.count > 1, Int.random(in: 0..<100) < (level == 2 ? 48 : 25) { return scored[min(scored.count-1,Int.random(in: 1...min(3,scored.count-1)))].0 }
        if level <= 6, scored.count > 2, Int.random(in: 0..<100) < 12 { return scored[Int.random(in: 1...min(2,scored.count-1))].0 }
        return best.0
    }
    private static func search(_ p: ChessPosition, depth: Int, alpha: Int, beta: Int, nodes: inout Int, budget: Int) -> Int {
        nodes += 1
        if nodes >= budget { return evaluate(p) }
        if depth <= 0 { return evaluate(p) }
        let moves = ordered(p.legalMoves(), in:p)
        if moves.isEmpty { return p.inCheck(p.turn) ? -25000-depth : 0 }
        var a = alpha
        for m in moves {
            let score = -search(p.applying(m),depth:depth-1,alpha:-beta,beta:-a,nodes:&nodes,budget:budget)
            if score > a { a=score }; if a >= beta || nodes >= budget { break }
        }
        return a
    }
    private static func ordered(_ moves: [ChessMove], in p: ChessPosition) -> [ChessMove] {
        moves.sorted { a,b in
            let av = (p.board[a.to]?.kind.value ?? 0) * 10 - (p.board[a.from]?.kind.value ?? 0) + (a.promotion?.value ?? 0)
            let bv = (p.board[b.to]?.kind.value ?? 0) * 10 - (p.board[b.from]?.kind.value ?? 0) + (b.promotion?.value ?? 0)
            return av > bv
        }
    }
    private static func evaluate(_ p: ChessPosition) -> Int {
        var score = 0
        for i in 0..<64 { guard let piece=p.board[i] else { continue }; let r=i/8,f=i%8
            var value=piece.kind.value
            let center = 7-(abs(3-r)+abs(3-f))
            if piece.kind == .pawn { value += (piece.color == .white ? 6-r : r-1)*7 + center*2 }
            if piece.kind == .knight || piece.kind == .bishop { value += center*5 }
            if piece.kind == .king && p.fullmove > 15 { value += center*2 }
            score += piece.color == .white ? value : -value
        }
        return p.turn == .white ? score : -score
    }
}

// MARK: - Chess sounds

@MainActor private final class ChessAudio: ObservableObject {
    @Published var musicEnabled = true
    @Published var soundsEnabled = true
    private var player: AVAudioPlayer?
    func start() {
        guard musicEnabled else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode:.default, options:[.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if player == nil, let url = Bundle.main.url(forResource:"chess_ambient",withExtension:"m4a") { player = try? AVAudioPlayer(contentsOf:url); player?.numberOfLoops = -1; player?.volume = 0.24; player?.prepareToPlay() }
        player?.play()
    }
    func stop() { player?.pause() }
    func updateMusic() { musicEnabled ? start() : stop() }
    func move() { if soundsEnabled { AudioServicesPlaySystemSound(1104) } }
    func capture() { if soundsEnabled { AudioServicesPlaySystemSound(1054) } }
}

private enum ChessBoardTheme: String, CaseIterable, Identifiable {
    case classic = "Классическая", forest = "Лесная", ocean = "Океан", lavender = "Лавандовая", midnight = "Ночная"
    var id: String { rawValue }
    var light: Color { switch self { case .classic: Color(red:0.93,green:0.85,blue:0.72); case .forest: Color(red:0.83,green:0.88,blue:0.76); case .ocean: Color(red:0.78,green:0.88,blue:0.92); case .lavender: Color(red:0.91,green:0.86,blue:0.95); case .midnight: Color(red:0.66,green:0.69,blue:0.77) } }
    var dark: Color { switch self { case .classic: Color(red:0.58,green:0.39,blue:0.25); case .forest: Color(red:0.28,green:0.45,blue:0.32); case .ocean: Color(red:0.20,green:0.43,blue:0.57); case .lavender: Color(red:0.48,green:0.36,blue:0.60); case .midnight: Color(red:0.20,green:0.23,blue:0.34) } }
}

@MainActor struct ChessHomeView: View {
    var isActive: Bool = false
    @State private var position = ChessPosition.initial
    @State private var history: [ChessPosition] = [.initial]
    @State private var selected: Int? = nil
    @State private var difficulty = 5
    @State private var theme: ChessBoardTheme = .classic
    @State private var playerColor: ChessColor = .white
    @State private var thinking = false
    @State private var showWelcome = false
    @State private var showSettings = false
    @StateObject private var audio = ChessAudio()
    @State private var lastMove: ChessMove? = nil
    @State private var hintMove: ChessMove? = nil
    @State private var moveLog: [String] = []
    @State private var botTaskID = UUID()
    private let files = Array(repeating: GridItem(.flexible(),spacing:0),count:8)
    private var legal: [ChessMove] { position.legalMoves() }
    private var gameOver: Bool { legal.isEmpty || position.halfmove >= 100 }
    private var humanTurn: Bool { position.turn == playerColor && !thinking && !gameOver }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    VStack(spacing:5) {
                        Text("ШАХМАТЫ").font(.system(size:12,weight:.bold,design:.rounded)).tracking(3).foregroundStyle(.secondary)
                        Text("Думай на несколько ходов вперёд").font(.title2.bold())
                        Text(position.status).font(.subheadline.weight(.medium)).foregroundStyle(position.inCheck(position.turn) ? .orange : .secondary)
                    }.padding(.top,8)
                    LazyVGrid(columns:files,spacing:0) {
                        ForEach(0..<64,id:\.self) { i in
                            let piece = position.board[i]
                            Button { tapSquare(i) } label: {
                                ZStack {
                                    Rectangle().fill(((i/8+i%8)%2 == 0) ? theme.light : theme.dark)
                                    if lastMove?.from == i || lastMove?.to == i { Rectangle().fill(Color.yellow.opacity(0.25)) }
                                    if hintMove?.from == i || hintMove?.to == i { Rectangle().fill(Color.green.opacity(0.30)) }
                                    if selected == i { Rectangle().fill(Color.yellow.opacity(0.45)); Rectangle().stroke(Color.yellow,lineWidth:3) }
                                    if legal.contains(where:{$0.from == selected && $0.to == i}) { Circle().fill(Color.black.opacity(piece == nil ? 0.22 : 0)).frame(width:piece == nil ? 15:0,height:piece == nil ? 15:0); if piece != nil { Circle().stroke(Color.black.opacity(0.35),lineWidth:4).padding(4) } }
                                    if let piece { Text(piece.symbol).font(.system(size:34,weight:.regular)).foregroundStyle(piece.color == .white ? Color.white : Color.black).shadow(color:piece.color == .white ? .black.opacity(0.55) : .white.opacity(0.25),radius:1,x:0,y:1) }
                                    if i%8 == 0 { Text("\(8-i/8)").font(.system(size:8,weight:.bold)).foregroundStyle(((i/8+i%8)%2 == 0) ? theme.dark : theme.light).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(2) }
                                    if i/8 == 7 { Text(String(UnicodeScalar(97+i%8)!)).font(.system(size:8,weight:.bold)).foregroundStyle(((i/8+i%8)%2 == 0) ? theme.dark : theme.light).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing).padding(2) }
                                }.aspectRatio(1,contentMode:.fit)
                            }.buttonStyle(.plain).disabled(!humanTurn)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(.primary.opacity(0.12),lineWidth:1)).shadow(color:.black.opacity(0.12),radius:8,y:4)
                    HStack(spacing:10) {
                        Label("Уровень \(difficulty)",systemImage:"brain.head.profile").font(.subheadline.bold())
                        Spacer()
                        Picker("Сложность",selection:$difficulty) { ForEach(1...10,id:\.self) { Text("\($0)").tag($0) } }.pickerStyle(.menu).tint(.primary)
                    }.padding(.horizontal,4)
                    HStack(spacing:10) {
                        Button { undo() } label: { Label("Назад",systemImage:"arrow.uturn.backward").frame(maxWidth:.infinity) }.buttonStyle(.bordered).disabled(history.count < 2 || thinking)
                        Button { reset() } label: { Label("Новая игра",systemImage:"arrow.clockwise").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent)
                        Button { requestHint() } label: { Label("Подсказка",systemImage:"lightbulb").frame(maxWidth:.infinity) }.buttonStyle(.bordered).disabled(!humanTurn)
                    }
                    HStack { Text(thinking ? "Компьютер думает…" : "Вы играете за \(playerColor == .white ? "белых" : "чёрных")").font(.footnote).foregroundStyle(.secondary); Spacer(); if thinking { ProgressView().controlSize(.small) } }
                    if !moveLog.isEmpty {
                        VStack(alignment:.leading,spacing:6) {
                            Text("История партии").font(.subheadline.bold())
                            Text(moveLog.enumerated().map { index,move in index % 2 == 0 ? "\(index/2+1). \(move)" : move }.joined(separator:"   "))
                                .font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:12))
                    }
                    if gameOver { Text(position.status).font(.headline).foregroundStyle(.orange).padding(.vertical,8) }
                    Text("Выберите фигуру, затем клетку для хода. Нажмите «Назад», чтобы отменить ход.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding()
            }
            .background(Color(uiColor:.systemGroupedBackground))
            .navigationTitle("Шахматы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { showSettings = true } label: { Image(systemName:"paintpalette") } } }
            .alert("Давай улучшим стратегическое мышление",isPresented:$showWelcome) { Button("Начать партию",role:.cancel) {} } message: { Text("Сделай ход, продумай ответ соперника и тренируйся каждый день.") }
            .sheet(isPresented:$showSettings) { settingsSheet }
            .onAppear { if isActive { showWelcome = true; audio.start(); startBotIfNeeded() } }
            .onChange(of:isActive) { _,active in
                if active { showWelcome = true; audio.start(); startBotIfNeeded() } else { audio.stop() }
            }
            .onChange(of:audio.musicEnabled) { _,_ in audio.updateMusic() }
            .onChange(of:playerColor) { _,_ in reset(); startBotIfNeeded() }
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Оформление доски") { Picker("Тема",selection:$theme) { ForEach(ChessBoardTheme.allCases) { Text($0.rawValue).tag($0) } } }
                Section("Соперник") {
                    Picker("Сложность",selection:$difficulty) { ForEach(1...10,id:\.self) { Text("\($0) — \(difficultyName($0))").tag($0) } }
                    Picker("Ваш цвет",selection:$playerColor) { Text("Белые").tag(ChessColor.white); Text("Чёрные").tag(ChessColor.black) }
                }
                Section("Звук") {
                    Toggle("Фоновая музыка",isOn:$audio.musicEnabled)
                    Toggle("Звуки ходов и взятий",isOn:$audio.soundsEnabled)
                }
                Section { Text("Музыка создана специально для SchoolPlanner. Её можно выключить независимо от звуков ходов.").font(.footnote).foregroundStyle(.secondary) }
            }.navigationTitle("Настройки шахмат").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement:.confirmationAction) { Button("Готово") { showSettings=false } } }
        }.presentationDetents([.medium,.large])
    }
    private func difficultyName(_ level:Int) -> String { ["Учебный","Очень лёгкий","Лёгкий","Ниже среднего","Средний","Уверенный","Сильный","Очень сильный","Мастер","Эксперт"][level-1] }
    private func tapSquare(_ i:Int) {
        guard humanTurn else { return }
        if let from=selected, let move=legal.first(where:{$0.from==from && $0.to==i}) { makeMove(move); return }
        if let p=position.board[i], p.color == playerColor { selected=i } else { selected=nil }
    }
    private func makeMove(_ move:ChessMove) {
        let capture = position.board[move.to] != nil || move.enPassant
        moveLog.append("\(squareName(move.from))\(capture ? "×" : "–")\(squareName(move.to))")
        position = position.applying(move); history.append(position); lastMove=move; selected=nil; hintMove=nil
        if capture { audio.capture() } else { audio.move() }
        startBotIfNeeded()
    }
    private func startBotIfNeeded() {
        guard position.turn != playerColor, !gameOver, !thinking else { return }
        thinking=true
        let snapshot=position, level=difficulty, taskID=UUID()
        botTaskID=taskID
        Task.detached(priority:.userInitiated) { let move=ChessEngine.bestMove(in:snapshot,level:level)
            await MainActor.run {
                if let move, self.botTaskID == taskID, self.position == snapshot {
                    let capture = self.position.board[move.to] != nil || move.enPassant
                    self.moveLog.append("\(self.squareName(move.from))\(capture ? "×" : "–")\(self.squareName(move.to))")
                    self.position=self.position.applying(move); self.history.append(self.position); self.lastMove=move; self.audio.move()
                }
                if self.botTaskID == taskID { self.thinking=false }
            }
        }
    }
    private func undo() {
        guard history.count > 1, !thinking else { return }
        history.removeLast()
        if !moveLog.isEmpty { moveLog.removeLast() }
        if history.count > 1 { history.removeLast(); if !moveLog.isEmpty { moveLog.removeLast() } }
        position=history.last ?? .initial; selected=nil; lastMove=nil; hintMove=nil
    }
    private func reset() { botTaskID=UUID(); position = .initial; history=[position]; selected=nil; lastMove=nil; hintMove=nil; moveLog=[]; thinking=false }
    private func squareName(_ square:Int) -> String { "\(String(UnicodeScalar(97+square%8)!))\(8-square/8)" }
    private func requestHint() {
        let snapshot=position, level=min(7,max(3,difficulty))
        Task.detached(priority:.userInitiated) { let move=ChessEngine.bestMove(in:snapshot,level:level)
            await MainActor.run { if self.position == snapshot, let move { self.hintMove=move } }
        }
    }
}

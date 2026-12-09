import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

/// Standard chess piece types.
enum ChessPieceType {
  pawn,
  knight,
  bishop,
  rook,
  queen,
  king;

  int get materialValue {
    switch (this) {
      case ChessPieceType.pawn:
        return 100;
      case ChessPieceType.knight:
        return 320;
      case ChessPieceType.bishop:
        return 330;
      case ChessPieceType.rook:
        return 500;
      case ChessPieceType.queen:
        return 900;
      case ChessPieceType.king:
        return 20000;
    }
  }

  String get shortLabel {
    switch (this) {
      case ChessPieceType.pawn:
        return 'P';
      case ChessPieceType.knight:
        return 'N';
      case ChessPieceType.bishop:
        return 'B';
      case ChessPieceType.rook:
        return 'R';
      case ChessPieceType.queen:
        return 'Q';
      case ChessPieceType.king:
        return 'K';
    }
  }
}

/// Immutable chess piece on the board.
class ChessPiece {
  const ChessPiece({required this.type, required this.owner});

  final ChessPieceType type;
  final int owner; // 0 = White (bottom), 1 = Black (top)

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': type.index,
        'o': owner,
      };

  static ChessPiece fromJson(Map<String, dynamic> json) {
    final t = ((json['t'] as num?) ?? 0).toInt().clamp(0, 5);
    final o = ((json['o'] as num?) ?? 0).toInt().clamp(0, 1);
    return ChessPiece(type: ChessPieceType.values[t], owner: o);
  }
}

/// Legal chess move with special flags.
class ChessMove {
  const ChessMove({
    required this.from,
    required this.to,
    this.isCapture = false,
    this.isEnPassant = false,
    this.isCastleKingSide = false,
    this.isCastleQueenSide = false,
    this.promotion,
  });

  final int from; // 0..63
  final int to; // 0..63
  final bool isCapture;
  final bool isEnPassant;
  final bool isCastleKingSide;
  final bool isCastleQueenSide;
  final ChessPieceType? promotion;

  int get fromRow => from ~/ 8;
  int get fromCol => from % 8;
  int get toRow => to ~/ 8;
  int get toCol => to % 8;
}

class _ChessHistoryEntry {
  _ChessHistoryEntry({
    required this.board,
    required this.currentPlayer,
    required this.castlingMask,
    required this.epSquare,
    required this.halfMoveClock,
    required this.moveCount,
    required this.capturedByWhite,
    required this.capturedByBlack,
    required this.lastFrom,
    required this.lastTo,
  });

  final List<ChessPiece?> board;
  final int currentPlayer;
  final int castlingMask;
  final int? epSquare;
  final int halfMoveClock;
  final int moveCount;
  final List<ChessPiece> capturedByWhite;
  final List<ChessPiece> capturedByBlack;
  final int? lastFrom;
  final int? lastTo;
}

/// Full 8x8 Chess engine with castling, en passant, promotion, check/mate/stalemate, and 3-tier AI.
class ChessEngine {
  ChessEngine({this.vsBot = false}) {
    reset();
  }

  static const int _castleWK = 1;
  static const int _castleWQ = 2;
  static const int _castleBK = 4;
  static const int _castleBQ = 8;

  bool vsBot;
  List<ChessPiece?> board = List<ChessPiece?>.filled(64, null);
  int currentPlayer = 0; // 0 = White, 1 = Black
  int castlingMask = 15;
  int? epSquare;
  int halfMoveClock = 0;
  int moveCount = 0;
  int? lastFrom;
  int? lastTo;

  bool isFinished = false;
  int? winnerIndex; // null on draw/stalemate
  String endReason = '';
  bool isInCheck = false;

  final List<ChessPiece> capturedByWhite = <ChessPiece>[];
  final List<ChessPiece> capturedByBlack = <ChessPiece>[];
  final List<_ChessHistoryEntry> _history = <_ChessHistoryEntry>[];
  final math.Random _rng = math.Random();

  bool get canUndo => _history.isNotEmpty;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<ChessPiece?>.filled(64, null);

    const backRank = <ChessPieceType>[
      ChessPieceType.rook,
      ChessPieceType.knight,
      ChessPieceType.bishop,
      ChessPieceType.queen,
      ChessPieceType.king,
      ChessPieceType.bishop,
      ChessPieceType.knight,
      ChessPieceType.rook,
    ];

    for (int c = 0; c < 8; c++) {
      board[c] = ChessPiece(type: backRank[c], owner: 1);
      board[8 + c] = const ChessPiece(type: ChessPieceType.pawn, owner: 1);
      board[48 + c] = const ChessPiece(type: ChessPieceType.pawn, owner: 0);
      board[56 + c] = ChessPiece(type: backRank[c], owner: 0);
    }

    currentPlayer = 0;
    castlingMask = 15;
    epSquare = null;
    halfMoveClock = 0;
    moveCount = 0;
    lastFrom = null;
    lastTo = null;
    isFinished = false;
    winnerIndex = null;
    endReason = '';
    isInCheck = false;
    capturedByWhite.clear();
    capturedByBlack.clear();
    _history.clear();
  }

  int? findKingSquare(int player) {
    for (int i = 0; i < 64; i++) {
      final p = board[i];
      if (p != null && p.owner == player && p.type == ChessPieceType.king) {
        return i;
      }
    }
    return null;
  }

  List<ChessMove> legalMovesForSquare(int sq) {
    final piece = board[sq];
    if (piece == null || piece.owner != currentPlayer || isFinished) {
      return const <ChessMove>[];
    }
    return legalMovesFor(currentPlayer)
        .where((m) => m.from == sq)
        .toList(growable: false);
  }

  List<ChessMove> legalMovesFor(int player) {
    final pseudo = _generatePseudoMoves(
      board,
      player,
      castlingMask,
      epSquare,
    );
    final legal = <ChessMove>[];
    for (final move in pseudo) {
      final copy = List<ChessPiece?>.from(board);
      _applyRawMove(copy, move);
      if (!_isKingAttacked(copy, player)) {
        legal.add(move);
      }
    }
    return legal;
  }

  bool applyMove(ChessMove move) {
    if (isFinished) return false;
    final legal = legalMovesFor(currentPlayer);
    final matched = legal.where((m) =>
        m.from == move.from &&
        m.to == move.to &&
        m.promotion == move.promotion);
    if (matched.isEmpty) return false;
    final actual = matched.first;

    _history.add(
      _ChessHistoryEntry(
        board: List<ChessPiece?>.from(board),
        currentPlayer: currentPlayer,
        castlingMask: castlingMask,
        epSquare: epSquare,
        halfMoveClock: halfMoveClock,
        moveCount: moveCount,
        capturedByWhite: List<ChessPiece>.from(capturedByWhite),
        capturedByBlack: List<ChessPiece>.from(capturedByBlack),
        lastFrom: lastFrom,
        lastTo: lastTo,
      ),
    );

    final moving = board[actual.from]!;
    ChessPiece? captured = board[actual.to];
    if (actual.isEnPassant) {
      final capRow = actual.fromRow;
      final capCol = actual.toCol;
      captured = board[capRow * 8 + capCol];
    }

    if (captured != null) {
      if (currentPlayer == 0) {
        capturedByWhite.add(captured);
      } else {
        capturedByBlack.add(captured);
      }
    }

    _applyRawMove(board, actual);

    // Update castling rights.
    if (moving.type == ChessPieceType.king) {
      if (moving.owner == 0) {
        castlingMask &= ~(_castleWK | _castleWQ);
      } else {
        castlingMask &= ~(_castleBK | _castleBQ);
      }
    }
    if (actual.from == 63 || actual.to == 63) castlingMask &= ~_castleWK;
    if (actual.from == 56 || actual.to == 56) castlingMask &= ~_castleWQ;
    if (actual.from == 7 || actual.to == 7) castlingMask &= ~_castleBK;
    if (actual.from == 0 || actual.to == 0) castlingMask &= ~_castleBQ;

    // Update en passant square.
    if (moving.type == ChessPieceType.pawn &&
        (actual.fromRow - actual.toRow).abs() == 2) {
      final midRow = (actual.fromRow + actual.toRow) ~/ 2;
      epSquare = midRow * 8 + actual.fromCol;
    } else {
      epSquare = null;
    }

    if (moving.type == ChessPieceType.pawn || actual.isCapture) {
      halfMoveClock = 0;
    } else {
      halfMoveClock++;
    }

    lastFrom = actual.from;
    lastTo = actual.to;
    moveCount++;
    currentPlayer = 1 - currentPlayer;

    _refreshGameStatus();
    return true;
  }

  void _refreshGameStatus() {
    isInCheck = _isKingAttacked(board, currentPlayer);
    final nextMoves = legalMovesFor(currentPlayer);

    if (nextMoves.isEmpty) {
      isFinished = true;
      if (isInCheck) {
        winnerIndex = 1 - currentPlayer;
        endReason = 'Checkmate';
      } else {
        winnerIndex = null;
        endReason = 'Stalemate';
      }
      return;
    }

    if (halfMoveClock >= 100) {
      isFinished = true;
      winnerIndex = null;
      endReason = '50-Move Draw';
      return;
    }

    if (_isInsufficientMaterial()) {
      isFinished = true;
      winnerIndex = null;
      endReason = 'Insufficient Material';
      return;
    }

    isFinished = false;
    winnerIndex = null;
    endReason = '';
  }

  bool _isInsufficientMaterial() {
    final whiteMinors = <ChessPieceType>[];
    final blackMinors = <ChessPieceType>[];
    final bishopColors = <int>[];

    for (int i = 0; i < 64; i++) {
      final p = board[i];
      if (p == null || p.type == ChessPieceType.king) continue;
      if (p.type == ChessPieceType.pawn ||
          p.type == ChessPieceType.rook ||
          p.type == ChessPieceType.queen) {
        return false;
      }
      if (p.type == ChessPieceType.bishop) {
        bishopColors.add(((i ~/ 8) + (i % 8)) % 2);
      }
      if (p.owner == 0) {
        whiteMinors.add(p.type);
      } else {
        blackMinors.add(p.type);
      }
    }

    if (whiteMinors.isEmpty && blackMinors.isEmpty) return true;
    if (whiteMinors.length <= 1 && blackMinors.isEmpty) return true;
    if (blackMinors.length <= 1 && whiteMinors.isEmpty) return true;
    if (whiteMinors.length == 1 &&
        blackMinors.length == 1 &&
        whiteMinors[0] == ChessPieceType.bishop &&
        blackMinors[0] == ChessPieceType.bishop &&
        bishopColors.length == 2 &&
        bishopColors[0] == bishopColors[1]) {
      return true;
    }
    return false;
  }

  bool undo() {
    if (_history.isEmpty) return false;
    // In vsBot mode, undo back to the human player's turn if possible.
    if (vsBot && _history.length >= 2 && currentPlayer == 0 && !isFinished) {
      _history.removeLast();
    }
    final prev = _history.removeLast();
    board = prev.board;
    currentPlayer = prev.currentPlayer;
    castlingMask = prev.castlingMask;
    epSquare = prev.epSquare;
    halfMoveClock = prev.halfMoveClock;
    moveCount = prev.moveCount;
    capturedByWhite
      ..clear()
      ..addAll(prev.capturedByWhite);
    capturedByBlack
      ..clear()
      ..addAll(prev.capturedByBlack);
    lastFrom = prev.lastFrom;
    lastTo = prev.lastTo;
    _refreshGameStatus();
    return true;
  }

  List<int> materialScores() {
    int w = 0;
    int b = 0;
    for (final p in board) {
      if (p == null || p.type == ChessPieceType.king) continue;
      final val = p.type.materialValue ~/ 100;
      if (p.owner == 0) {
        w += val;
      } else {
        b += val;
      }
    }
    return <int>[w, b];
  }

  // ==================== MOVE GENERATION ====================

  static void _applyRawMove(List<ChessPiece?> b, ChessMove m) {
    final moving = b[m.from];
    if (moving == null) return;
    b[m.from] = null;

    if (m.isEnPassant) {
      final capSq = m.fromRow * 8 + m.toCol;
      b[capSq] = null;
    }

    if (m.isCastleKingSide) {
      final r = m.fromRow;
      b[r * 8 + 5] = b[r * 8 + 7];
      b[r * 8 + 7] = null;
    } else if (m.isCastleQueenSide) {
      final r = m.fromRow;
      b[r * 8 + 3] = b[r * 8 + 0];
      b[r * 8 + 0] = null;
    }

    b[m.to] = m.promotion != null
        ? ChessPiece(type: m.promotion!, owner: moving.owner)
        : moving;
  }

  static List<ChessMove> _generatePseudoMoves(
    List<ChessPiece?> b,
    int player,
    int castlingMask,
    int? epSq,
  ) {
    final moves = <ChessMove>[];
    final pawnDir = player == 0 ? -1 : 1;
    final startRow = player == 0 ? 6 : 1;
    final promoRow = player == 0 ? 0 : 7;

    for (int sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (p == null || p.owner != player) continue;
      final r = sq ~/ 8;
      final c = sq % 8;

      switch (p.type) {
        case ChessPieceType.pawn:
          final oneR = r + pawnDir;
          if (oneR >= 0 && oneR < 8) {
            final oneSq = oneR * 8 + c;
            if (b[oneSq] == null) {
              moves.add(ChessMove(
                from: sq,
                to: oneSq,
                promotion: oneR == promoRow ? ChessPieceType.queen : null,
              ));
              if (r == startRow) {
                final twoR = r + pawnDir * 2;
                final twoSq = twoR * 8 + c;
                if (b[twoSq] == null) {
                  moves.add(ChessMove(from: sq, to: twoSq));
                }
              }
            }
            for (final dc in const <int>[-1, 1]) {
              final nc = c + dc;
              if (nc < 0 || nc >= 8) continue;
              final capSq = oneR * 8 + nc;
              final target = b[capSq];
              if (target != null && target.owner != player) {
                moves.add(ChessMove(
                  from: sq,
                  to: capSq,
                  isCapture: true,
                  promotion: oneR == promoRow ? ChessPieceType.queen : null,
                ));
              } else if (epSq == capSq) {
                moves.add(ChessMove(
                  from: sq,
                  to: capSq,
                  isCapture: true,
                  isEnPassant: true,
                ));
              }
            }
          }
          break;

        case ChessPieceType.knight:
          const jumps = <List<int>>[
            <int>[-2, -1],
            <int>[-2, 1],
            <int>[-1, -2],
            <int>[-1, 2],
            <int>[1, -2],
            <int>[1, 2],
            <int>[2, -1],
            <int>[2, 1],
          ];
          for (final d in jumps) {
            final nr = r + d[0];
            final nc = c + d[1];
            if (nr < 0 || nr >= 8 || nc < 0 || nc >= 8) continue;
            final to = nr * 8 + nc;
            final target = b[to];
            if (target == null) {
              moves.add(ChessMove(from: sq, to: to));
            } else if (target.owner != player) {
              moves.add(ChessMove(from: sq, to: to, isCapture: true));
            }
          }
          break;

        case ChessPieceType.bishop:
          _addSlidingMoves(b, sq, r, c, player, _diagDirs, moves);
          break;

        case ChessPieceType.rook:
          _addSlidingMoves(b, sq, r, c, player, _orthoDirs, moves);
          break;

        case ChessPieceType.queen:
          _addSlidingMoves(b, sq, r, c, player, _allDirs, moves);
          break;

        case ChessPieceType.king:
          for (final d in _allDirs) {
            final nr = r + d[0];
            final nc = c + d[1];
            if (nr < 0 || nr >= 8 || nc < 0 || nc >= 8) continue;
            final to = nr * 8 + nc;
            final target = b[to];
            if (target == null) {
              moves.add(ChessMove(from: sq, to: to));
            } else if (target.owner != player) {
              moves.add(ChessMove(from: sq, to: to, isCapture: true));
            }
          }
          // Castling
          final homeRow = player == 0 ? 7 : 0;
          final ksBit = player == 0 ? _castleWK : _castleBK;
          final qsBit = player == 0 ? _castleWQ : _castleBQ;
          if (r == homeRow && c == 4 && !_isSquareAttacked(b, sq, 1 - player)) {
            if ((castlingMask & ksBit) != 0 &&
                b[homeRow * 8 + 5] == null &&
                b[homeRow * 8 + 6] == null &&
                b[homeRow * 8 + 7]?.type == ChessPieceType.rook &&
                b[homeRow * 8 + 7]?.owner == player &&
                !_isSquareAttacked(b, homeRow * 8 + 5, 1 - player) &&
                !_isSquareAttacked(b, homeRow * 8 + 6, 1 - player)) {
              moves.add(ChessMove(
                from: sq,
                to: homeRow * 8 + 6,
                isCastleKingSide: true,
              ));
            }
            if ((castlingMask & qsBit) != 0 &&
                b[homeRow * 8 + 3] == null &&
                b[homeRow * 8 + 2] == null &&
                b[homeRow * 8 + 1] == null &&
                b[homeRow * 8 + 0]?.type == ChessPieceType.rook &&
                b[homeRow * 8 + 0]?.owner == player &&
                !_isSquareAttacked(b, homeRow * 8 + 3, 1 - player) &&
                !_isSquareAttacked(b, homeRow * 8 + 2, 1 - player)) {
              moves.add(ChessMove(
                from: sq,
                to: homeRow * 8 + 2,
                isCastleQueenSide: true,
              ));
            }
          }
          break;
      }
    }
    return moves;
  }

  static void _addSlidingMoves(
    List<ChessPiece?> b,
    int sq,
    int r,
    int c,
    int player,
    List<List<int>> dirs,
    List<ChessMove> out,
  ) {
    for (final d in dirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final to = nr * 8 + nc;
        final target = b[to];
        if (target == null) {
          out.add(ChessMove(from: sq, to: to));
        } else {
          if (target.owner != player) {
            out.add(ChessMove(from: sq, to: to, isCapture: true));
          }
          break;
        }
        nr += d[0];
        nc += d[1];
      }
    }
  }

  static const List<List<int>> _diagDirs = <List<int>>[
    <int>[-1, -1],
    <int>[-1, 1],
    <int>[1, -1],
    <int>[1, 1],
  ];

  static const List<List<int>> _orthoDirs = <List<int>>[
    <int>[-1, 0],
    <int>[1, 0],
    <int>[0, -1],
    <int>[0, 1],
  ];

  static const List<List<int>> _allDirs = <List<int>>[
    <int>[-1, -1],
    <int>[-1, 1],
    <int>[1, -1],
    <int>[1, 1],
    <int>[-1, 0],
    <int>[1, 0],
    <int>[0, -1],
    <int>[0, 1],
  ];

  static bool _isKingAttacked(List<ChessPiece?> b, int player) {
    for (int i = 0; i < 64; i++) {
      final p = b[i];
      if (p != null && p.owner == player && p.type == ChessPieceType.king) {
        return _isSquareAttacked(b, i, 1 - player);
      }
    }
    return false;
  }

  static bool _isSquareAttacked(List<ChessPiece?> b, int sq, int byPlayer) {
    final r = sq ~/ 8;
    final c = sq % 8;

    // Pawn attacks
    final pawnSourceRow = byPlayer == 0 ? r + 1 : r - 1;
    if (pawnSourceRow >= 0 && pawnSourceRow < 8) {
      for (final dc in const <int>[-1, 1]) {
        final pc = c + dc;
        if (pc >= 0 && pc < 8) {
          final p = b[pawnSourceRow * 8 + pc];
          if (p != null && p.owner == byPlayer && p.type == ChessPieceType.pawn) {
            return true;
          }
        }
      }
    }

    // Knight attacks
    const knightOffsets = <List<int>>[
      <int>[-2, -1],
      <int>[-2, 1],
      <int>[-1, -2],
      <int>[-1, 2],
      <int>[1, -2],
      <int>[1, 2],
      <int>[2, -1],
      <int>[2, 1],
    ];
    for (final d in knightOffsets) {
      final nr = r + d[0];
      final nc = c + d[1];
      if (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final p = b[nr * 8 + nc];
        if (p != null &&
            p.owner == byPlayer &&
            p.type == ChessPieceType.knight) {
          return true;
        }
      }
    }

    // King adjacent
    for (final d in _allDirs) {
      final nr = r + d[0];
      final nc = c + d[1];
      if (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final p = b[nr * 8 + nc];
        if (p != null && p.owner == byPlayer && p.type == ChessPieceType.king) {
          return true;
        }
      }
    }

    // Orthogonal rays (Rook / Queen)
    for (final d in _orthoDirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final p = b[nr * 8 + nc];
        if (p != null) {
          if (p.owner == byPlayer &&
              (p.type == ChessPieceType.rook ||
                  p.type == ChessPieceType.queen)) {
            return true;
          }
          break;
        }
        nr += d[0];
        nc += d[1];
      }
    }

    // Diagonal rays (Bishop / Queen)
    for (final d in _diagDirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final p = b[nr * 8 + nc];
        if (p != null) {
          if (p.owner == byPlayer &&
              (p.type == ChessPieceType.bishop ||
                  p.type == ChessPieceType.queen)) {
            return true;
          }
          break;
        }
        nr += d[0];
        nc += d[1];
      }
    }

    return false;
  }

  // ==================== 3-TIER BOT AI ====================

  ChessMove? chooseBotMove({BotDifficulty difficulty = BotDifficulty.hard}) {
    final legal = legalMovesFor(currentPlayer);
    if (legal.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final captures = legal.where((m) => m.isCapture).toList();
      if (captures.isNotEmpty && _rng.nextDouble() < 0.45) {
        return captures[_rng.nextInt(captures.length)];
      }
      return legal[_rng.nextInt(legal.length)];
    }

    final search = _FastChessSearch(_encodeBoard(board));
    final depth = difficulty == BotDifficulty.superHard ? 3 : 2;
    final useQuiescence = difficulty == BotDifficulty.superHard;
    final bestPacked = search.findBestMove(
      player: currentPlayer,
      castlingMask: castlingMask,
      epSq: epSquare ?? -1,
      depth: depth,
      useQuiescence: useQuiescence,
      rng: _rng,
    );

    if (bestPacked != null) {
      final from = bestPacked & 63;
      final to = (bestPacked >> 6) & 63;
      final match = legal.where((m) => m.from == from && m.to == to);
      if (match.isNotEmpty) return match.first;
    }

    return legal[_rng.nextInt(legal.length)];
  }

  static Int8List _encodeBoard(List<ChessPiece?> src) {
    final out = Int8List(64);
    for (int i = 0; i < 64; i++) {
      final p = src[i];
      if (p == null) continue;
      final code = p.type.index + 1; // 1..6
      out[i] = p.owner == 0 ? code : -code;
    }
    return out;
  }

  // ==================== SERIALIZATION ====================

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'currentPlayer': currentPlayer,
        'castlingMask': castlingMask,
        'epSquare': epSquare,
        'halfMoveClock': halfMoveClock,
        'moveCount': moveCount,
        'lastFrom': lastFrom,
        'lastTo': lastTo,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'endReason': endReason,
        'board': board.map((p) => p?.toJson()).toList(),
        'capW': capturedByWhite.map((p) => p.toJson()).toList(),
        'capB': capturedByBlack.map((p) => p.toJson()).toList(),
      };

  static ChessEngine fromJson(Map<String, dynamic> json) {
    final engine = ChessEngine(vsBot: (json['vsBot'] as bool?) ?? false);
    final rawBoard = json['board'] as List?;
    if (rawBoard != null && rawBoard.length == 64) {
      for (int i = 0; i < 64; i++) {
        final item = rawBoard[i];
        engine.board[i] = item is Map<String, dynamic>
            ? ChessPiece.fromJson(item)
            : null;
      }
    }
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.castlingMask = ((json['castlingMask'] as num?) ?? 15).toInt();
    engine.epSquare = (json['epSquare'] as num?)?.toInt();
    engine.halfMoveClock = ((json['halfMoveClock'] as num?) ?? 0).toInt();
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    engine.lastFrom = (json['lastFrom'] as num?)?.toInt();
    engine.lastTo = (json['lastTo'] as num?)?.toInt();
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    engine.endReason = (json['endReason'] as String?) ?? '';

    engine.capturedByWhite.clear();
    final capW = json['capW'] as List?;
    if (capW != null) {
      for (final item in capW) {
        if (item is Map<String, dynamic>) {
          engine.capturedByWhite.add(ChessPiece.fromJson(item));
        }
      }
    }
    engine.capturedByBlack.clear();
    final capB = json['capB'] as List?;
    if (capB != null) {
      for (final item in capB) {
        if (item is Map<String, dynamic>) {
          engine.capturedByBlack.add(ChessPiece.fromJson(item));
        }
      }
    }
    engine._refreshGameStatus();
    return engine;
  }
}

/// High-speed Int8List Alpha-Beta + Quiescence + Piece-Square Table search engine.
class _FastChessSearch {
  _FastChessSearch(this.board);

  final Int8List board;

  static const List<int> _pieceVal = <int>[0, 100, 320, 330, 500, 900, 20000];

  // Piece-square tables from White's perspective (row 0 = top/8th rank, row 7 = bottom/1st rank).
  static const List<int> _pawnPst = <int>[
    0, 0, 0, 0, 0, 0, 0, 0,
    50, 50, 50, 50, 50, 50, 50, 50,
    10, 10, 20, 30, 30, 20, 10, 10,
    5, 5, 10, 27, 27, 10, 5, 5,
    0, 0, 0, 24, 24, 0, 0, 0,
    5, -5, -10, 0, 0, -10, -5, 5,
    5, 10, 10, -22, -22, 10, 10, 5,
    0, 0, 0, 0, 0, 0, 0, 0,
  ];

  static const List<int> _knightPst = <int>[
    -50, -40, -30, -30, -30, -30, -40, -50,
    -40, -20, 0, 0, 0, 0, -20, -40,
    -30, 0, 10, 15, 15, 10, 0, -30,
    -30, 5, 15, 20, 20, 15, 5, -30,
    -30, 0, 15, 20, 20, 15, 0, -30,
    -30, 5, 10, 15, 15, 10, 5, -30,
    -40, -20, 0, 5, 5, 0, -20, -40,
    -50, -40, -30, -30, -30, -30, -40, -50,
  ];

  static const List<int> _bishopPst = <int>[
    -20, -10, -10, -10, -10, -10, -10, -20,
    -10, 0, 0, 0, 0, 0, 0, -10,
    -10, 0, 5, 10, 10, 5, 0, -10,
    -10, 5, 5, 10, 10, 5, 5, -10,
    -10, 0, 10, 10, 10, 10, 0, -10,
    -10, 10, 10, 10, 10, 10, 10, -10,
    -10, 5, 0, 0, 0, 0, 5, -10,
    -20, -10, -10, -10, -10, -10, -10, -20,
  ];

  static const List<int> _rookPst = <int>[
    0, 0, 0, 0, 0, 0, 0, 0,
    5, 10, 10, 10, 10, 10, 10, 5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    0, 0, 0, 5, 5, 0, 0, 0,
  ];

  static const List<int> _queenPst = <int>[
    -20, -10, -10, -5, -5, -10, -10, -20,
    -10, 0, 0, 0, 0, 0, 0, -10,
    -10, 0, 5, 5, 5, 5, 0, -10,
    -5, 0, 5, 5, 5, 5, 0, -5,
    0, 0, 5, 5, 5, 5, 0, -5,
    -10, 5, 5, 5, 5, 5, 0, -10,
    -10, 0, 5, 0, 0, 0, 0, -10,
    -20, -10, -10, -5, -5, -10, -10, -20,
  ];

  static const List<int> _kingPst = <int>[
    -30, -40, -40, -50, -50, -40, -40, -30,
    -30, -40, -40, -50, -50, -40, -40, -30,
    -30, -40, -40, -50, -50, -40, -40, -30,
    -30, -40, -40, -50, -50, -40, -40, -30,
    -20, -30, -30, -40, -40, -30, -30, -20,
    -10, -20, -20, -20, -20, -20, -20, -10,
    20, 20, 0, 0, 0, 0, 20, 20,
    20, 30, 10, 0, 0, 10, 30, 20,
  ];

  // Move packing:
  // bits 0..5: from
  // bits 6..11: to
  // bit 12: capture flag
  // bit 13: ep flag
  // bit 14: castle KS
  // bit 15: castle QS
  // bit 16: promo to Queen
  int? findBestMove({
    required int player,
    required int castlingMask,
    required int epSq,
    required int depth,
    required bool useQuiescence,
    required math.Random rng,
  }) {
    final moves = _genLegal(board, player, castlingMask, epSq);
    if (moves.isEmpty) return null;
    _orderMoves(board, moves);

    int bestScore = -999999;
    final bestMoves = <int>[];
    int alpha = -999999;
    const int beta = 999999;

    for (final m in moves) {
      final nextBoard = Int8List.fromList(board);
      final nextState = _applyFast(nextBoard, m, player, castlingMask);
      final score = -_alphaBeta(
        nextBoard,
        1 - player,
        nextState.castling,
        nextState.ep,
        depth - 1,
        -beta,
        -alpha,
        useQuiescence,
      );
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(m);
      } else if (score == bestScore) {
        bestMoves.add(m);
      }
      if (score > alpha) alpha = score;
    }

    return bestMoves[rng.nextInt(bestMoves.length)];
  }

  int _alphaBeta(
    Int8List b,
    int player,
    int castling,
    int epSq,
    int depth,
    int alpha,
    int beta,
    bool useQuiescence,
  ) {
    if (depth <= 0) {
      if (useQuiescence) {
        return _quiescence(b, player, castling, epSq, alpha, beta, 3);
      }
      return _evaluate(b, player);
    }

    final moves = _genLegal(b, player, castling, epSq);
    if (moves.isEmpty) {
      if (_isKingInCheckFast(b, player)) {
        return -100000 - depth * 100;
      }
      return 0; // Stalemate
    }

    _orderMoves(b, moves);

    int best = -999999;
    for (final m in moves) {
      final nextBoard = Int8List.fromList(b);
      final nextState = _applyFast(nextBoard, m, player, castling);
      final score = -_alphaBeta(
        nextBoard,
        1 - player,
        nextState.castling,
        nextState.ep,
        depth - 1,
        -beta,
        -alpha,
        useQuiescence,
      );
      if (score > best) best = score;
      if (score > alpha) alpha = score;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _quiescence(
    Int8List b,
    int player,
    int castling,
    int epSq,
    int alpha,
    int beta,
    int qDepth,
  ) {
    final standPat = _evaluate(b, player);
    if (qDepth <= 0) return standPat;
    if (standPat >= beta) return beta;
    if (alpha < standPat) alpha = standPat;

    final captures = _genLegal(b, player, castling, epSq, capturesOnly: true);
    if (captures.isEmpty) return standPat;
    _orderMoves(b, captures);

    for (final m in captures) {
      final nextBoard = Int8List.fromList(b);
      final nextState = _applyFast(nextBoard, m, player, castling);
      final score = -_quiescence(
        nextBoard,
        1 - player,
        nextState.castling,
        nextState.ep,
        -beta,
        -alpha,
        qDepth - 1,
      );
      if (score >= beta) return beta;
      if (score > alpha) alpha = score;
    }
    return alpha;
  }

  int _evaluate(Int8List b, int player) {
    int whiteScore = 0;
    for (int i = 0; i < 64; i++) {
      final code = b[i];
      if (code == 0) continue;
      final absCode = code > 0 ? code : -code;
      final pstIdx = code > 0 ? i : (7 - (i ~/ 8)) * 8 + (i % 8);
      int pos = 0;
      switch (absCode) {
        case 1:
          pos = _pawnPst[pstIdx];
          break;
        case 2:
          pos = _knightPst[pstIdx];
          break;
        case 3:
          pos = _bishopPst[pstIdx];
          break;
        case 4:
          pos = _rookPst[pstIdx];
          break;
        case 5:
          pos = _queenPst[pstIdx];
          break;
        case 6:
          pos = _kingPst[pstIdx];
          break;
      }
      final total = _pieceVal[absCode] + pos;
      if (code > 0) {
        whiteScore += total;
      } else {
        whiteScore -= total;
      }
    }
    return player == 0 ? whiteScore : -whiteScore;
  }

  void _orderMoves(Int8List b, List<int> moves) {
    moves.sort((a, bMove) => _moveScore(b, bMove).compareTo(_moveScore(b, a)));
  }

  int _moveScore(Int8List b, int m) {
    int score = 0;
    final from = m & 63;
    final to = (m >> 6) & 63;
    final isCap = (m & (1 << 12)) != 0;
    final isPromo = (m & (1 << 16)) != 0;
    if (isCap) {
      final victim = b[to].abs();
      final attacker = b[from].abs();
      score += 1000 + _pieceVal[victim == 0 ? 1 : victim] * 10 - _pieceVal[attacker];
    }
    if (isPromo) score += 900;
    final toR = to ~/ 8;
    final toC = to % 8;
    if (toR >= 2 && toR <= 5 && toC >= 2 && toC <= 5) {
      score += 15;
    }
    return score;
  }

  static ({int castling, int ep}) _applyFast(
    Int8List b,
    int m,
    int player,
    int castling,
  ) {
    final from = m & 63;
    final to = (m >> 6) & 63;
    final isEp = (m & (1 << 13)) != 0;
    final isCK = (m & (1 << 14)) != 0;
    final isCQ = (m & (1 << 15)) != 0;
    final isPromo = (m & (1 << 16)) != 0;

    final moving = b[from];
    b[from] = 0;
    if (isEp) {
      final capSq = (from ~/ 8) * 8 + (to % 8);
      b[capSq] = 0;
    }
    if (isCK) {
      final r = from ~/ 8;
      b[r * 8 + 5] = b[r * 8 + 7];
      b[r * 8 + 7] = 0;
    } else if (isCQ) {
      final r = from ~/ 8;
      b[r * 8 + 3] = b[r * 8 + 0];
      b[r * 8 + 0] = 0;
    }

    b[to] = isPromo ? (player == 0 ? 5 : -5) : moving;

    int nextCast = castling;
    if (moving.abs() == 6) {
      nextCast &= player == 0 ? ~3 : ~12;
    }
    if (from == 63 || to == 63) nextCast &= ~1;
    if (from == 56 || to == 56) nextCast &= ~2;
    if (from == 7 || to == 7) nextCast &= ~4;
    if (from == 0 || to == 0) nextCast &= ~8;

    int nextEp = -1;
    if (moving.abs() == 1 && ((from ~/ 8) - (to ~/ 8)).abs() == 2) {
      nextEp = (((from ~/ 8) + (to ~/ 8)) ~/ 2) * 8 + (from % 8);
    }
    return (castling: nextCast, ep: nextEp);
  }

  static List<int> _genLegal(
    Int8List b,
    int player,
    int castling,
    int epSq, {
    bool capturesOnly = false,
  }) {
    final pseudo = _genPseudo(b, player, castling, epSq, capturesOnly);
    final legal = <int>[];
    for (final m in pseudo) {
      final copy = Int8List.fromList(b);
      _applyFast(copy, m, player, castling);
      if (!_isKingInCheckFast(copy, player)) {
        legal.add(m);
      }
    }
    return legal;
  }

  static List<int> _genPseudo(
    Int8List b,
    int player,
    int castling,
    int epSq,
    bool capturesOnly,
  ) {
    final moves = <int>[];
    final sign = player == 0 ? 1 : -1;
    final pawnDir = player == 0 ? -1 : 1;
    final startRow = player == 0 ? 6 : 1;
    final promoRow = player == 0 ? 0 : 7;

    for (int sq = 0; sq < 64; sq++) {
      final code = b[sq];
      if (code == 0 || (code > 0 ? 0 : 1) != player) continue;
      final type = code.abs();
      final r = sq ~/ 8;
      final c = sq % 8;

      if (type == 1) {
        final oneR = r + pawnDir;
        if (oneR >= 0 && oneR < 8) {
          final promoFlag = oneR == promoRow ? (1 << 16) : 0;
          if (!capturesOnly || promoFlag != 0) {
            final oneSq = oneR * 8 + c;
            if (b[oneSq] == 0) {
              moves.add(sq | (oneSq << 6) | promoFlag);
              if (!capturesOnly && r == startRow) {
                final twoSq = (r + pawnDir * 2) * 8 + c;
                if (b[twoSq] == 0) {
                  moves.add(sq | (twoSq << 6));
                }
              }
            }
          }
          for (final dc in const <int>[-1, 1]) {
            final nc = c + dc;
            if (nc < 0 || nc >= 8) continue;
            final capSq = oneR * 8 + nc;
            final target = b[capSq];
            if (target != 0 && target * sign < 0) {
              moves.add(sq | (capSq << 6) | (1 << 12) | promoFlag);
            } else if (capSq == epSq) {
              moves.add(sq | (capSq << 6) | (1 << 12) | (1 << 13));
            }
          }
        }
      } else if (type == 2) {
        const jumps = <List<int>>[
          <int>[-2, -1],
          <int>[-2, 1],
          <int>[-1, -2],
          <int>[-1, 2],
          <int>[1, -2],
          <int>[1, 2],
          <int>[2, -1],
          <int>[2, 1],
        ];
        for (final d in jumps) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (nr < 0 || nr >= 8 || nc < 0 || nc >= 8) continue;
          final to = nr * 8 + nc;
          final target = b[to];
          if (target == 0) {
            if (!capturesOnly) moves.add(sq | (to << 6));
          } else if (target * sign < 0) {
            moves.add(sq | (to << 6) | (1 << 12));
          }
        }
      } else if (type == 3 || type == 4 || type == 5) {
        final dirs = type == 3
            ? ChessEngine._diagDirs
            : type == 4
                ? ChessEngine._orthoDirs
                : ChessEngine._allDirs;
        for (final d in dirs) {
          int nr = r + d[0];
          int nc = c + d[1];
          while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
            final to = nr * 8 + nc;
            final target = b[to];
            if (target == 0) {
              if (!capturesOnly) moves.add(sq | (to << 6));
            } else {
              if (target * sign < 0) {
                moves.add(sq | (to << 6) | (1 << 12));
              }
              break;
            }
            nr += d[0];
            nc += d[1];
          }
        }
      } else if (type == 6) {
        for (final d in ChessEngine._allDirs) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (nr < 0 || nr >= 8 || nc < 0 || nc >= 8) continue;
          final to = nr * 8 + nc;
          final target = b[to];
          if (target == 0) {
            if (!capturesOnly) moves.add(sq | (to << 6));
          } else if (target * sign < 0) {
            moves.add(sq | (to << 6) | (1 << 12));
          }
        }
        if (!capturesOnly) {
          final homeRow = player == 0 ? 7 : 0;
          final ksBit = player == 0 ? 1 : 4;
          final qsBit = player == 0 ? 2 : 8;
          if (r == homeRow &&
              c == 4 &&
              !_isAttackedFast(b, sq, 1 - player)) {
            if ((castling & ksBit) != 0 &&
                b[homeRow * 8 + 5] == 0 &&
                b[homeRow * 8 + 6] == 0 &&
                b[homeRow * 8 + 7] == sign * 4 &&
                !_isAttackedFast(b, homeRow * 8 + 5, 1 - player) &&
                !_isAttackedFast(b, homeRow * 8 + 6, 1 - player)) {
              moves.add(sq | ((homeRow * 8 + 6) << 6) | (1 << 14));
            }
            if ((castling & qsBit) != 0 &&
                b[homeRow * 8 + 3] == 0 &&
                b[homeRow * 8 + 2] == 0 &&
                b[homeRow * 8 + 1] == 0 &&
                b[homeRow * 8 + 0] == sign * 4 &&
                !_isAttackedFast(b, homeRow * 8 + 3, 1 - player) &&
                !_isAttackedFast(b, homeRow * 8 + 2, 1 - player)) {
              moves.add(sq | ((homeRow * 8 + 2) << 6) | (1 << 15));
            }
          }
        }
      }
    }
    return moves;
  }

  static bool _isKingInCheckFast(Int8List b, int player) {
    final kingCode = player == 0 ? 6 : -6;
    for (int i = 0; i < 64; i++) {
      if (b[i] == kingCode) {
        return _isAttackedFast(b, i, 1 - player);
      }
    }
    return false;
  }

  static bool _isAttackedFast(Int8List b, int sq, int byPlayer) {
    final r = sq ~/ 8;
    final c = sq % 8;
    final sign = byPlayer == 0 ? 1 : -1;

    final pawnR = byPlayer == 0 ? r + 1 : r - 1;
    if (pawnR >= 0 && pawnR < 8) {
      if (c > 0 && b[pawnR * 8 + c - 1] == sign) return true;
      if (c < 7 && b[pawnR * 8 + c + 1] == sign) return true;
    }

    const jumps = <List<int>>[
      <int>[-2, -1],
      <int>[-2, 1],
      <int>[-1, -2],
      <int>[-1, 2],
      <int>[1, -2],
      <int>[1, 2],
      <int>[2, -1],
      <int>[2, 1],
    ];
    for (final d in jumps) {
      final nr = r + d[0];
      final nc = c + d[1];
      if (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        if (b[nr * 8 + nc] == sign * 2) return true;
      }
    }

    for (final d in ChessEngine._allDirs) {
      final nr = r + d[0];
      final nc = c + d[1];
      if (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        if (b[nr * 8 + nc] == sign * 6) return true;
      }
    }

    for (final d in ChessEngine._orthoDirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final v = b[nr * 8 + nc];
        if (v != 0) {
          if (v == sign * 4 || v == sign * 5) return true;
          break;
        }
        nr += d[0];
        nc += d[1];
      }
    }

    for (final d in ChessEngine._diagDirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < 8 && nc >= 0 && nc < 8) {
        final v = b[nr * 8 + nc];
        if (v != 0) {
          if (v == sign * 3 || v == sign * 5) return true;
          break;
        }
        nr += d[0];
        nc += d[1];
      }
    }

    return false;
  }
}

/// Interactive Chess screen wrapping [GameShell] with vector Staunton pieces.
class ChessScreen extends StatefulWidget {
  const ChessScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<ChessScreen> createState() => _ChessScreenState();
}

class _ChessScreenState extends State<ChessScreen> {
  late ChessEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int? _selectedSq;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.chess);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = ChessEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.chess);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = ChessEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'chess_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _selectedSq = null;
    _showVictoryOverlay = _engine.isFinished;
    _isNewHighScore = false;
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  Future<void> _saveProgressOrResult() async {
    final scores = _engine.materialScores();
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.chess,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: scores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) {
        setState(() => _isNewHighScore = isNew);
      }
      return;
    }

    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.chess,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: scores,
        isFinished: false,
        winnerIndex: null,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(difficulty: _difficulty);
        if (move != null) {
          _executeMove(move);
        }
      });
    }
  }

  void _handleSquareTap(int sq) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_selectedSq != null) {
      final legalForSelected = _engine.legalMovesForSquare(_selectedSq!);
      final matching = legalForSelected.where((m) => m.to == sq);
      if (matching.isNotEmpty) {
        _executeMove(matching.first);
        return;
      }
    }

    final piece = _engine.board[sq];
    if (piece != null && piece.owner == _engine.currentPlayer) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _selectedSq = _selectedSq == sq ? null : sq;
      });
    } else if (_selectedSq != null) {
      setState(() => _selectedSq = null);
    }
  }

  Future<void> _executeMove(ChessMove move) async {
    if (!_engine.applyMove(move)) return;

    if (move.isCapture) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    }

    setState(() {
      _selectedSq = null;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.winnerIndex == null
            ? ArcadeSfx.tick
            : (_engine.vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win),
      );
    } else if (_engine.isInCheck) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    await _saveProgressOrResult();
    _maybeTriggerBot();
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo()) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _selectedSq = null;
        _showVictoryOverlay = false;
      });
      _saveProgressOrResult();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'chess_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedSq = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveProgressOrResult();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.chess);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final selectedMoves = (_selectedSq != null && !isBotThinking)
        ? _engine.legalMovesForSquare(_selectedSq!)
        : const <ChessMove>[];
    final targetSquares = selectedMoves.map((m) => m.to).toSet();
    final kingCheckSq =
        _engine.isInCheck ? _engine.findKingSquare(_engine.currentPlayer) : null;

    String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotThinking) {
      status = 'Bot (${_difficulty.label}) is calculating...';
    } else if (_engine.isInCheck) {
      status = 'CHECK! Defend your King';
    } else if (_selectedSq != null) {
      status = selectedMoves.isEmpty
          ? 'No legal moves for this piece'
          : '${selectedMoves.length} legal move${selectedMoves.length == 1 ? '' : 's'} highlighted';
    } else {
      status = 'White plays Cyan · Black plays Coral';
    }

    final scores = _engine.materialScores();
    final winnerName = _engine.winnerIndex == null
        ? 'Draw'
        : (_engine.winnerIndex == 0
            ? (_playerNames.isNotEmpty ? _playerNames[0] : 'White')
            : (_engine.vsBot
                ? 'Bot (${_difficulty.label})'
                : (_playerNames.length > 1 ? _playerNames[1] : 'Black')));

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? '${_engine.endReason} after ${_engine.moveCount} moves!'
          : '$winnerName won by ${_engine.endReason} in ${_engine.moveCount} moves!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo ? _handleUndo : null,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      board: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _CapturedTray(
            label: 'Black Captured',
            pieces: _engine.capturedByBlack,
            accent: ArcadeColors.coral,
            advantage: scores[1] - scores[0],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgBoard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _engine.isInCheck
                        ? ArcadeColors.coral.withValues(alpha: 0.85)
                        : activeColor.withValues(alpha: 0.5),
                    width: 2,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: (_engine.isInCheck ? ArcadeColors.coral : activeColor)
                          .withValues(alpha: 0.16),
                      blurRadius: 22,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Column(
                    children: List<Widget>.generate(8, (r) {
                      return Expanded(
                        child: Row(
                          children: List<Widget>.generate(8, (c) {
                            final sq = r * 8 + c;
                            final isDark = (r + c).isOdd;
                            final piece = _engine.board[sq];
                            final isSelected = _selectedSq == sq;
                            final isTarget = targetSquares.contains(sq);
                            final isLast =
                                _engine.lastFrom == sq || _engine.lastTo == sq;
                            final isCheckSq = kingCheckSq == sq;

                            Color tileColor = isDark
                                ? const Color(0xFF152036)
                                : const Color(0xFF23304C);
                            if (isLast) {
                              tileColor = Color.lerp(
                                tileColor,
                                activeColor,
                                0.18,
                              )!;
                            }
                            if (isSelected) {
                              tileColor = activeColor.withValues(alpha: 0.34);
                            }
                            if (isCheckSq) {
                              tileColor = ArcadeColors.coral.withValues(alpha: 0.48);
                            }

                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _handleSquareTap(sq),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: tileColor,
                                    border: isSelected
                                        ? Border.all(
                                            color: Colors.white,
                                            width: 1.8,
                                          )
                                        : isCheckSq
                                            ? Border.all(
                                                color: ArcadeColors.coral,
                                                width: 2,
                                              )
                                            : null,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: <Widget>[
                                      if (c == 0)
                                        Positioned(
                                          top: 2,
                                          left: 3,
                                          child: Text(
                                            '${8 - r}',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w700,
                                              color: ArcadeColors.textMuted
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      if (r == 7)
                                        Positioned(
                                          bottom: 1,
                                          right: 3,
                                          child: Text(
                                            String.fromCharCode(97 + c),
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w700,
                                              color: ArcadeColors.textMuted
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      if (piece != null)
                                        Padding(
                                          padding: const EdgeInsets.all(3),
                                          child: _ChessPieceGraphic(
                                            piece: piece,
                                            isSelected: isSelected,
                                          ),
                                        ),
                                      if (isTarget)
                                        piece == null
                                            ? FractionallySizedBox(
                                                widthFactor: 0.34,
                                                heightFactor: 0.34,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: activeColor
                                                        .withValues(alpha: 0.8),
                                                    boxShadow: <BoxShadow>[
                                                      BoxShadow(
                                                        color: activeColor
                                                            .withValues(
                                                                alpha: 0.5),
                                                        blurRadius: 8,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              )
                                            : Container(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: activeColor,
                                                    width: 2.6,
                                                  ),
                                                ),
                                                margin: const EdgeInsets.all(2),
                                              ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          _CapturedTray(
            label: 'White Captured',
            pieces: _engine.capturedByWhite,
            accent: ArcadeColors.cyan,
            advantage: scores[0] - scores[1],
          ),
        ],
      ),
    );
  }
}

class _CapturedTray extends StatelessWidget {
  const _CapturedTray({
    required this.label,
    required this.pieces,
    required this.accent,
    required this.advantage,
  });

  final String label;
  final List<ChessPiece> pieces;
  final Color accent;
  final int advantage;

  @override
  Widget build(BuildContext context) {
    final sorted = List<ChessPiece>.from(pieces)
      ..sort((a, b) => b.type.materialValue.compareTo(a.type.materialValue));

    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ArcadeColors.bgElevated.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: accent.withValues(alpha: 0.9),
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: sorted.isEmpty
                ? const Text(
                    '—',
                    style: TextStyle(
                      color: ArcadeColors.textMuted,
                      fontSize: 11,
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: sorted.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 2),
                    itemBuilder: (_, i) => SizedBox(
                      width: 20,
                      height: 20,
                      child: _ChessPieceGraphic(piece: sorted[i]),
                    ),
                  ),
          ),
          if (advantage > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '+$advantage',
                style: TextStyle(
                  color: accent,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChessPieceGraphic extends StatelessWidget {
  const _ChessPieceGraphic({
    required this.piece,
    this.isSelected = false,
  });

  final ChessPiece piece;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final baseColor =
        piece.owner == 0 ? ArcadeColors.cyan : ArcadeColors.coral;
    return Transform.scale(
      scale: isSelected ? 1.08 : 1.0,
      child: CustomPaint(
        painter: _ChessPiecePainter(
          type: piece.type,
          fillColor: baseColor,
          isWhiteSide: piece.owner == 0,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ChessPiecePainter extends CustomPainter {
  _ChessPiecePainter({
    required this.type,
    required this.fillColor,
    required this.isWhiteSide,
  });

  final ChessPieceType type;
  final Color fillColor;
  final bool isWhiteSide;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color.lerp(fillColor, Colors.white, isWhiteSide ? 0.38 : 0.2)!,
          fillColor,
          Color.lerp(fillColor, Colors.black, 0.3)!,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: isWhiteSide ? 0.85 : 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.055).clamp(1.0, 2.2)
      ..strokeJoin = StrokeJoin.round;

    final path = Path();

    void addBase() {
      path.addRRect(RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, h * 0.84),
          width: w * 0.68,
          height: h * 0.14,
        ),
        Radius.circular(w * 0.06),
      ));
    }

    switch (type) {
      case ChessPieceType.pawn:
        addBase();
        path.moveTo(cx - w * 0.22, h * 0.77);
        path.quadraticBezierTo(cx - w * 0.09, h * 0.52, cx - w * 0.11, h * 0.42);
        path.lineTo(cx + w * 0.11, h * 0.42);
        path.quadraticBezierTo(cx + w * 0.09, h * 0.52, cx + w * 0.22, h * 0.77);
        path.close();
        path.addOval(Rect.fromCircle(
          center: Offset(cx, h * 0.30),
          radius: w * 0.17,
        ));
        break;

      case ChessPieceType.rook:
        addBase();
        path.moveTo(cx - w * 0.24, h * 0.77);
        path.lineTo(cx - w * 0.19, h * 0.34);
        path.lineTo(cx - w * 0.26, h * 0.30);
        path.lineTo(cx - w * 0.26, h * 0.16);
        path.lineTo(cx - w * 0.14, h * 0.16);
        path.lineTo(cx - w * 0.14, h * 0.24);
        path.lineTo(cx - w * 0.06, h * 0.24);
        path.lineTo(cx - w * 0.06, h * 0.16);
        path.lineTo(cx + w * 0.06, h * 0.16);
        path.lineTo(cx + w * 0.06, h * 0.24);
        path.lineTo(cx + w * 0.14, h * 0.24);
        path.lineTo(cx + w * 0.14, h * 0.16);
        path.lineTo(cx + w * 0.26, h * 0.16);
        path.lineTo(cx + w * 0.26, h * 0.30);
        path.lineTo(cx + w * 0.19, h * 0.34);
        path.lineTo(cx + w * 0.24, h * 0.77);
        path.close();
        break;

      case ChessPieceType.knight:
        addBase();
        path.moveTo(cx - w * 0.24, h * 0.77);
        path.lineTo(cx - w * 0.18, h * 0.52);
        path.lineTo(cx - w * 0.04, h * 0.44);
        path.lineTo(cx - w * 0.22, h * 0.47);
        path.lineTo(cx - w * 0.28, h * 0.36);
        path.lineTo(cx - w * 0.10, h * 0.20);
        path.lineTo(cx - w * 0.08, h * 0.11);
        path.lineTo(cx + w * 0.04, h * 0.18);
        path.quadraticBezierTo(cx + w * 0.29, h * 0.26, cx + w * 0.24, h * 0.77);
        path.close();
        break;

      case ChessPieceType.bishop:
        addBase();
        path.moveTo(cx - w * 0.23, h * 0.77);
        path.quadraticBezierTo(cx - w * 0.22, h * 0.44, cx, h * 0.24);
        path.quadraticBezierTo(cx + w * 0.22, h * 0.44, cx + w * 0.23, h * 0.77);
        path.close();
        path.addOval(Rect.fromCircle(
          center: Offset(cx, h * 0.18),
          radius: w * 0.07,
        ));
        break;

      case ChessPieceType.queen:
        addBase();
        path.moveTo(cx - w * 0.26, h * 0.77);
        path.lineTo(cx - w * 0.34, h * 0.30);
        path.lineTo(cx - w * 0.16, h * 0.46);
        path.lineTo(cx - w * 0.12, h * 0.22);
        path.lineTo(cx, h * 0.44);
        path.lineTo(cx + w * 0.12, h * 0.22);
        path.lineTo(cx + w * 0.16, h * 0.46);
        path.lineTo(cx + w * 0.34, h * 0.30);
        path.lineTo(cx + w * 0.26, h * 0.77);
        path.close();
        for (final px in <double>[0.16, 0.38, 0.62, 0.84]) {
          path.addOval(Rect.fromCircle(
            center: Offset(w * px, h * (px == 0.38 || px == 0.62 ? 0.17 : 0.24)),
            radius: w * 0.045,
          ));
        }
        break;

      case ChessPieceType.king:
        addBase();
        path.moveTo(cx - w * 0.24, h * 0.77);
        path.quadraticBezierTo(cx - w * 0.29, h * 0.38, cx - w * 0.12, h * 0.36);
        path.lineTo(cx + w * 0.12, h * 0.36);
        path.quadraticBezierTo(cx + w * 0.29, h * 0.38, cx + w * 0.24, h * 0.77);
        path.close();
        // Crown cross
        path.addRect(Rect.fromCenter(
          center: Offset(cx, h * 0.22),
          width: w * 0.09,
          height: h * 0.22,
        ));
        path.addRect(Rect.fromCenter(
          center: Offset(cx, h * 0.20),
          width: w * 0.24,
          height: h * 0.07,
        ));
        break;
    }

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _ChessPiecePainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.isWhiteSide != isWhiteSide;
}

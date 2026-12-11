// C0 scout (Dec 11, 2026): "both programs run at once".
//
// Plain bff_noheads runs the 128-byte tape from byte 0, so the first program
// of a pair acts first and (E012) always overwrites the second. Here each
// program of the pair gets its own interpreter on the shared tape:
//   A starts at byte 0 and sees the tape as it is (itself, then B);
//   B starts at byte 64 and sees the tape rotated by 64 (itself, then A).
// The two take turns, one step each (A first), and each has the full step
// budget. A program that ends (runs off its view of the tape, or an
// unmatched bracket) stops; the other carries on. Commands, mutation and
// pairing are unchanged. The control is stock bff_noheads.
// Build with -DBFF_BOTH_SOLO to give B zero steps: that must reproduce
// bff_noheads byte for byte (sanity check only).

#define BFF_NO_REGISTER
#include "bff.inc.h"

namespace {

struct BffBoth : Bff {
  static const char *name() { return "bff_both"; }

  // One step of the interpreter whose view of the tape is rotated by `off`.
  // Positions (pc, heads) are in view coordinates, 0..127.
  static __device__ __host__ bool StepView(uint8_t *tape, int off, int &head0,
                                           int &head1, int &pc) {
    const int kMask = 2 * kSingleTapeSize - 1;
#define AT(x) tape[((x) + off) & kMask]
    switch (GetOpKind(AT(pc))) {
      case BffOp::kDec0:
        head0--;
        break;
      case BffOp::kInc0:
        head0++;
        break;
      case BffOp::kDec1:
        head1--;
        break;
      case BffOp::kInc1:
        head1++;
        break;
      case BffOp::kPlus:
        AT(head0)++;
        break;
      case BffOp::kMinus:
        AT(head0)--;
        break;
      case BffOp::kCopy01:
        AT(head1) = AT(head0);
        break;
      case BffOp::kCopy10:
        AT(head0) = AT(head1);
        break;
      case BffOp::kLoopStart:
        if (GetOpKind(AT(head0)) == BffOp::kNull) {
          size_t scanclosed = 1;
          pc++;
          for (; pc < (2 * kSingleTapeSize) && scanclosed > 0; pc++) {
            if (GetOpKind(AT(pc)) == BffOp::kLoopEnd) scanclosed--;
            if (GetOpKind(AT(pc)) == BffOp::kLoopStart) scanclosed++;
          }
          pc--;
          if (scanclosed != 0) {
            pc = 2 * kSingleTapeSize;
          }
        }
        break;
      case BffOp::kLoopEnd:
        if (GetOpKind(AT(head0)) != BffOp::kNull) {
          size_t scanopen = 1;
          pc--;
          for (; pc >= 0 && scanopen > 0; pc--) {
            if (GetOpKind(AT(pc)) == BffOp::kLoopEnd) scanopen++;
            if (GetOpKind(AT(pc)) == BffOp::kLoopStart) scanopen--;
          }
          pc++;
          if (scanopen != 0) {
            pc = -1;
          }
        }
        break;
      default:
        return false;
    }
#undef AT
    return true;
  }

  static __device__ __host__ size_t Evaluate(uint8_t *tape, size_t stepcount,
                                             bool debug) {
    const int kMask = 2 * kSingleTapeSize - 1;
    int pc[2] = {0, 0}, h0[2] = {0, 0}, h1[2] = {0, 0};
    bool alive[2] = {true, true};
#ifdef BFF_BOTH_SOLO
    alive[1] = false;
#endif
    size_t ops = 0;
    for (size_t i = 0; i < stepcount && (alive[0] || alive[1]); i++) {
      for (int w = 0; w < 2; w++) {
        if (!alive[w]) continue;
        h0[w] &= kMask;
        h1[w] &= kMask;
        if (StepView(tape, w * kSingleTapeSize, h0[w], h1[w], pc[w])) ops++;
        if (pc[w] < 0) {
          alive[w] = false;
          continue;
        }
        pc[w]++;
        if (pc[w] >= 2 * kSingleTapeSize) alive[w] = false;
      }
    }
    return ops;
  }
};

REGISTER(BffBoth);

}  // namespace

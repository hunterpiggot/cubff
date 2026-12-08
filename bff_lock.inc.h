/*
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Lock-and-key variant of bff_noheads (experiment E007).
//
// Each 64-byte program carries a key (byte 62) and a lock (byte 63). When two
// programs share a 128-byte tape, the "writer" is the program whose half the
// instruction pointer is in. A write (. , + -) that lands in the OTHER
// program's half only takes effect if the writer's key and the other
// program's lock differ in at most BFF_LOCK_K bits. Writes into the writer's
// own half always take effect. A blocked write still costs a step.
//
// Key and lock are ordinary tape bytes: copied by any replicator that copies
// its whole program, mutated like any other byte, and writable by the program
// itself.
//
// BFF_LOCK_K = 8 never blocks anything, so it must reproduce bff_noheads
// exactly. Including files define BFF_LOCK_K and BFF_LOCK_NAME.

#define BFF_CUSTOM_LOGIC
#include "bff.inc.h"

namespace {

const char *Bff::name() { return BFF_LOCK_NAME; }

__device__ __host__ inline bool LockAllowsWrite(const uint8_t *tape, int pc,
                                                int target) {
  int writer_half = pc / kSingleTapeSize;
  int target_half = target / kSingleTapeSize;
  if (writer_half == target_half) return true;
  uint8_t key = tape[writer_half * kSingleTapeSize + kSingleTapeSize - 2];
  uint8_t lock = tape[target_half * kSingleTapeSize + kSingleTapeSize - 1];
  uint8_t diff = key ^ lock;
  int bits = 0;
  for (; diff; diff >>= 1) bits += diff & 1;
  return bits <= BFF_LOCK_K;
}

bool __device__ Bff::EvaluateOne(uint8_t *tape, int &head0, int &head1,
                                 int &pc) {
  char cmd = tape[pc];
  switch (GetOpKind(cmd)) {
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
      if (LockAllowsWrite(tape, pc, head0)) tape[head0]++;
      break;
    case BffOp::kMinus:
      if (LockAllowsWrite(tape, pc, head0)) tape[head0]--;
      break;
    case BffOp::kCopy01:
      if (LockAllowsWrite(tape, pc, head1)) tape[head1] = tape[head0];
      break;
    case BffOp::kCopy10:
      if (LockAllowsWrite(tape, pc, head0)) tape[head0] = tape[head1];
      break;
    case BffOp::kLoopStart:
      if (GetOpKind(tape[head0]) == BffOp::kNull) {
        size_t scanclosed = 1;
        pc++;
        for (; pc < (2 * kSingleTapeSize) && scanclosed > 0; pc++) {
          if (GetOpKind(tape[pc]) == BffOp::kLoopEnd) scanclosed--;
          if (GetOpKind(tape[pc]) == BffOp::kLoopStart) scanclosed++;
        }
        pc--;
        if (scanclosed != 0) {
          pc = 2 * kSingleTapeSize;
        }
      }
      break;
    case BffOp::kLoopEnd:
      if (GetOpKind(tape[head0]) != BffOp::kNull) {
        size_t scanopen = 1;
        pc--;
        for (; pc >= 0 && scanopen > 0; pc--) {
          if (GetOpKind(tape[pc]) == BffOp::kLoopEnd) scanopen++;
          if (GetOpKind(tape[pc]) == BffOp::kLoopStart) scanopen--;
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
  return true;
}

}  // namespace

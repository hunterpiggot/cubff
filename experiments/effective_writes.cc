// E017 follow-up: which copy command really changes bytes? CPU only.
//
// The use-fuel meter counts copy commands run. A copy that writes the value
// already there changes nothing, so [{.,,,,>] is still a push copier although
// it runs mostly pulls. For every program this replays one meeting (program
// first, one random partner from its own soup, no mutation), sorts it by the
// meter's 3-to-1 rule (at least 16 copies) and counts the copies of each command
// that changed a byte.
//
// Output, one line per soup file and metered kind: number of meetings, mean
// bytes changed by push and by pull, meetings with 16+ changes, and among those
// how many had at least 3/4 of the changes made by the metered kind ("really own
// kind") or by the other command ("really other kind").
//
// Build: g++ -O2 -std=c++17 -pthread experiments/effective_writes.cc -o effective_writes
// Usage: effective_writes SOUP.dat [SOUP.dat ...]
#include <unistd.h>
#define main kind_origin_main
#include "kind_origin.cc"
#undef main

// Same interpreter as Run() in kind_origin.cc (checked on every meeting below).
// ep / el: pushes / pulls that changed a byte.
static void RunCountingChanges(u8 *t, int &np, int &nl, int &ep, int &el) {
  int h0 = 0, h1 = 0, pc = 0;
  np = nl = ep = el = 0;
  for (int i = 0; i < 8192; i++) {
    h0 &= 127; h1 &= 127;
    switch (t[pc]) {
      case '<': h0--; break;
      case '>': h0++; break;
      case '{': h1--; break;
      case '}': h1++; break;
      case '+': t[h0]++; break;
      case '-': t[h0]--; break;
      case '.': ep += t[h1] != t[h0]; t[h1] = t[h0]; np++; break;
      case ',': el += t[h0] != t[h1]; t[h0] = t[h1]; nl++; break;
      case '[':
        if (!t[h0]) {
          int s = 1;
          for (pc++; pc < 128 && s > 0; pc++) {
            if (t[pc] == ']') s--;
            if (t[pc] == '[') s++;
          }
          pc--;
          if (s) pc = 128;
        }
        break;
      case ']':
        if (t[h0]) {
          int s = 1;
          for (pc--; pc >= 0 && s > 0; pc--) {
            if (t[pc] == ']') s++;
            if (t[pc] == '[') s--;
          }
          pc++;
          if (s) pc = -1;
        }
        break;
    }
    if (pc < 0) break;
    if (++pc >= 128) break;
  }
}

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: SOUP.dat [SOUP.dat ...]\n"); return 2; }
  FILE *out = fdopen(dup(1), "w");
  if (!freopen("/dev/null", "w", stdout)) return 1;  // Load() prints a line
  for (int a = 1; a < argc; a++) {
    Soup s = Load(argv[a]);
    std::mt19937_64 r(5);
    size_t n[2] = {}, push[2] = {}, pull[2] = {}, big[2] = {}, own[2] = {}, other[2] = {};
    for (size_t i = 0; i < s.n; i++) {
      u8 t[128], u[128];
      memcpy(t, s.p(i), 64);
      memcpy(t + 64, s.p(r() % s.n), 64);
      memcpy(u, t, 128);
      int np, nl, ep, el, np2, nl2;
      RunCountingChanges(t, np, nl, ep, el);
      Run(u, np2, nl2, nullptr);
      if (np != np2 || nl != nl2 || memcmp(t, u, 128)) {
        fprintf(stderr, "interpreters disagree\n");
        return 1;
      }
      int k = np >= 16 && np >= 3 * nl ? 0 : nl >= 16 && nl >= 3 * np ? 1 : -1;
      if (k < 0) continue;
      n[k]++; push[k] += ep; pull[k] += el;
      if (ep + el < 16) continue;
      big[k]++;
      if (ep >= 3 * el) (k == 0 ? own : other)[k]++;
      else if (el >= 3 * ep) (k == 1 ? own : other)[k]++;
    }
    std::string name = argv[a];
    size_t cut = name.find("runs");
    if (cut != std::string::npos) name = name.substr(cut);
    for (int k = 0; k < 2; k++)
      fprintf(out, "%-52s metered %s %6zu | bytes changed per meeting: by push %5.1f, by pull %5.1f | 16+ changes %6zu: really own kind %6zu, really other kind %6zu\n",
              name.c_str(), k ? "pull" : "push", n[k], n[k] ? 1. * push[k] / n[k] : 0,
              n[k] ? 1. * pull[k] / n[k] : 0, big[k], own[k], other[k]);
  }
  fclose(out);
}

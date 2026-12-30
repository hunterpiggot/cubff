// Scout: a map where a program can copy only its NEIGHBOUR, never itself.
//
// Every meeting has three places next to each other on a wrapped 2D map:
//   A  runs. Its code is read-only, and execution cannot leave its 64 bytes.
//   B  an occupied neighbour of A. Read-only.
//   C  an empty neighbour of A (all zero bytes). The only place A can write.
// A's two heads address 128 bytes: a readable half, then C. The readable half is
//   mode other : B     (the new rule: A can never read itself)
//   mode self  : A     (the control: same map, deaths and meetings)
// The instructions are those of bff_noheads. Deaths blank a program at random.
// Mutation happens at birth: each byte of C is redrawn with probability MUT.
//
// Usage:
//   neighbour_copy_scout run MODE PLACE DEATH SEED EPOCHS SIDE MUT START.dat OUT
//     MODE other|self, PLACE map|mixed (mixed: B and C drawn from anywhere)
//   neighbour_copy_scout plant WHO CHECK DEATH SEED EPOCHS MUT MAP.dat OUT
//     continues a finished map (new rule) after replacing 1% of the living
//     programs, at random places, with hand-written ones.
//     WHO both|checker|twin (both: 1% of each). CHECK on|off: does '=' work?
//     '=' compares the byte under head 0 with A's own byte at the same spot and
//     stops the program if they differ. Off, it is a comment, as in stock BFF.
//     WHO badge: 1% checkers with a new badge, L (logged as checker), and 1%
//     fresh checkers with the usual badge, K (logged as twin).
//     A twin is the same program with a comment in place of its '='.
//   neighbour_copy_scout transplant START.dat   how many programs copy, by mode
//   neighbour_copy_scout who RUN.dat   who copies whom among 600 survivors
//   neighbour_copy_scout badges MAP.dat   judged with '=' working: how many
//     copiers check, and does blanking their '=' make them copy anything?
//     Planted lines are left out when MAP.line exists.
//   neighbour_copy_scout trial CHECK DEATH SEED EPOCHS SIDE MUT START.dat OUT
//     E018: 'run other map' from a fresh start with nothing planted and '=' on
//     or off. Every 2,000 rounds OUT.badges.csv gets the number of copiers that
//     check (judged with '=' working, whatever CHECK is) and the commonest
//     badges in hex. The map at round 20,000 is kept as OUT.r20000.dat.
//   neighbour_copy_scout pairs MAP.dat    do the two commonest badges copy each other?
//   neighbour_copy_scout rebalance ARM DEATH SEED EPOCHS MUT MAP.dat OUT [purge|inert|nofull|nohalf|watch]
//     purge (E020): programs that cannot copy are blanked at the start, after the
//     10% swap, and one that is born is never placed. Same seeds as without it.
//     OUT.csv then also gets: programs that cannot copy, those that copy
//     anything, births refused, and all copiers by label.
//     inert (E021): every child is placed as usual, but a program that does not
//     itself copy its own kind (its mirror image does not count) is never copied.
//     OUT.csv as with purge ('refused' counts the blocked copies), then the
//     number of living programs that nobody can copy.
//     nofull, nohalf (E022): inert split in two. nofull blocks copies only of
//     full freeloaders (neither the program nor its mirror image copies), nohalf
//     only of half freeloaders (it does not copy its own kind, its mirror image
//     does). watch: nothing is blocked, the run is E019's. All three also log who
//     copies whom, see kWatch below; that draws no random numbers.
//     E019: X and Y are the commonest and second badge of MAP. In whole 16x16
//     blocks, owners of one are replaced by random owners of the other until 10%
//     of the owners are left, then the map runs on with '=' on.
//     ARM first: X is made rare. ARM second: Y is made rare. ARM label: as second,
//     but the rare ones are then replaced by X owners too, so both groups have the
//     same badge and differ only in a hidden label (what chance alone does).
//     A child gets the label of the neighbour that was copied. OUT.csv, every
//     1,000 rounds: owners of the rare and common badge, and checkers by label.
//   neighbour_copy_scout slackers MAP.dat   share of programs counted as copiers
//     that do not copy their own kind themselves (only their mirror image does),
//     among all of them and among owners of the commonest badge
//   neighbour_copy_scout census MAP.dat   one such line for a finished map
//   neighbour_copy_scout test
#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

constexpr int T = 64;
constexpr int kSteps = 8192;
static bool g_check = false;  // is '=' a command?
static std::array<bool, 256> *g_seen = nullptr;  // bytes '=' found equal, if wanted
using Prog = std::array<uint8_t, T>;

struct Rng {
  uint64_t s;
  explicit Rng(uint64_t seed) : s(seed * 0x9E3779B97F4A7C15ull + 1) {}
  uint64_t next() {  // splitmix64
    uint64_t z = (s += 0x9E3779B97F4A7C15ull);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
  }
  uint32_t below(uint32_t n) { return ((next() >> 32) * n) >> 32; }
  double unit() { return (next() >> 11) * 0x1.0p-53; }
};

// Runs `code` (length code_len) with heads over the 128-byte `mem`. Writes
// below `write_from` are ignored. With code == mem, code_len 128 and
// write_from 0 this is exactly stock bff_noheads.
static void Execute(const uint8_t *code, int code_len, uint8_t *mem,
                    int write_from) {
  int pc = 0, h0 = 0, h1 = 0;
  for (int step = 0; step < kSteps; step++) {
    h0 &= 2 * T - 1;
    h1 &= 2 * T - 1;
    switch (code[pc]) {
      case '<': h0--; break;
      case '>': h0++; break;
      case '{': h1--; break;
      case '}': h1++; break;
      case '+': if (h0 >= write_from) mem[h0]++; break;
      case '-': if (h0 >= write_from) mem[h0]--; break;
      case '.': if (h1 >= write_from) mem[h1] = mem[h0]; break;
      case ',': if (h0 >= write_from) mem[h0] = mem[h1]; break;
      case '=':
        if (g_check && mem[h0] != code[h0 % T]) return;
        if (g_check && g_seen) (*g_seen)[mem[h0]] = true;
        break;
      case '[':
        if (!mem[h0]) {
          int depth = 1;
          for (pc++; pc < code_len && depth > 0; pc++) {
            if (code[pc] == ']') depth--;
            if (code[pc] == '[') depth++;
          }
          pc--;
          if (depth) return;
        }
        break;
      case ']':
        if (mem[h0]) {
          int depth = 1;
          for (pc--; pc >= 0 && depth > 0; pc--) {
            if (code[pc] == ']') depth++;
            if (code[pc] == '[') depth--;
          }
          pc++;
          if (depth) return;
        }
        break;
    }
    if (++pc >= code_len) return;
  }
}

// Same result as Execute(code, T, mem, T), about ten times faster. The code cannot
// change while it runs, so brackets and runs of comments are resolved once, up
// front (skipped comments still use up steps). A loop that comes back to the
// same state with no byte changed in between would repeat forever, so it ends.
static void ExecuteFast(const uint8_t *code, uint8_t *mem) {
  struct Op { uint8_t cmd; int8_t jump; uint8_t cost; };  // cost: steps to get here
  Op op[T + 1];
  int n = 0, open[T], depth = 0, last = -1;
  for (int i = 0; i < T; i++) {
    if (!code[i] || !strchr(g_check ? "[]+-.,<>{}=" : "[]+-.,<>{}", code[i])) continue;
    op[n] = {code[i], -1, (uint8_t)(i - last)};
    if (code[i] == '[') open[depth++] = n;
    if (code[i] == ']' && depth > 0) {
      op[n].jump = open[--depth];
      op[open[depth]].jump = n;
    }
    last = i;
    n++;
  }
  int h0 = 0, h1 = 0, step = 0, seen = -1;
  bool changed = true;
  auto put = [&](int at, uint8_t v) {
    if (at < T || mem[at] == v) return;
    mem[at] = v;
    changed = true;
  };
  for (int k = 0; k < n; k++) {
    step += op[k].cost;
    if (step > kSteps) return;
    h0 &= 2 * T - 1;
    h1 &= 2 * T - 1;
    switch (op[k].cmd) {
      case '<': h0--; break;
      case '>': h0++; break;
      case '{': h1--; break;
      case '}': h1++; break;
      case '+': put(h0, mem[h0] + 1); break;
      case '-': put(h0, mem[h0] - 1); break;
      case '.': put(h1, mem[h0]); break;
      case ',': put(h0, mem[h1]); break;
      case '=': if (mem[h0] != code[h0 % T]) return; break;
      case '[': if (!mem[h0]) { if (op[k].jump < 0) return; k = op[k].jump; } break;
      case ']':
        if (mem[h0]) {
          if (op[k].jump < 0) return;
          const int state = (k * 2 * T + h0) * 2 * T + h1;
          if (!changed && state == seen) return;
          if (changed) seen = state;
          changed = false;
          k = op[k].jump;
        }
        break;
    }
  }
}

// What A leaves in an empty slot when its readable half holds `read`.
static Prog Birth(const Prog &a, const Prog &read) {
  uint8_t mem[2 * T] = {};
  memcpy(mem, read.data(), T);
  ExecuteFast(a.data(), mem);
  Prog c;
  memcpy(c.data(), mem + T, T);
  return c;
}

static bool Empty(const Prog &p) {
  for (uint8_t b : p) if (b) return false;
  return true;
}

static Prog Mirror(const Prog &p) {
  Prog q;
  for (int i = 0; i < T; i++) q[i] = p[T - 1 - i];
  return q;
}

// Bytes in common, best over both orientations and every rotation.
static int Alike(const Prog &a, const Prog &b) {
  int best = 0;
  for (int r = 0; r < 2; r++)
    for (int s = 0; s < T; s++) {
      int n = 0;
      for (int i = 0; i < T; i++)
        n += a[i] == b[r ? (2 * T - 1 - i - s) % T : (i + s) % T];
      if (n > best) best = n;
    }
  return best;
}

static int Zeros(const Prog &p) {
  int n = 0;
  for (uint8_t b : p) n += b == 0;
  return n;
}

// Nearly blank programs: what is left when a copy breaks off early.
static bool Debris(const Prog &p) { return Zeros(p) >= 48; }

// The child is alike B on 48 of 64 bytes and is not just a blank slot that
// happens to be alike a nearly blank B.
static bool Copies(const Prog &a, const Prog &b) {
  if (Debris(b)) return false;
  const Prog c = Birth(a, b);
  return !Debris(c) && Alike(c, b) >= 48;
}

struct NoiseTemplates {
  std::vector<Prog> t;
  NoiseTemplates() {
    Rng r(12345);
    for (int k = 0; k < 4; k++) {
      Prog p;
      for (auto &b : p) b = 1 + r.below(255);  // no zeros
      t.push_back(p);
    }
  }
};

// 0 = cannot copy, 3 = cannot copy and is debris, 1 = copies anything (at least 3 of 4 noise programs),
// 2 = picky: copies its own kind but not noise. A program and its mirror image
// alternate down a lineage, so a program counts if either of the two copies.
static bool CanCopy(int ability) { return ability == 1 || ability == 2; }

// p itself copies its own kind, in either orientation. Its mirror image copying
// does not count.
static bool CopiesItself(const Prog &p) { return Copies(p, p) || Copies(p, Mirror(p)); }

static int Ability(const Prog &p) {
  static const NoiseTemplates noise;
  const Prog m = Mirror(p);
  bool own = false;
  for (const Prog *a : {&p, &m}) {
    int n = 0;
    for (const Prog &t : noise.t) n += Copies(*a, t);
    if (n >= 3) return 1;
    own = own || Copies(*a, p) || Copies(*a, m);
  }
  return own ? 2 : Debris(p) ? 3 : 0;
}

struct ProgHash {
  size_t operator()(const Prog &p) const {
    uint64_t h = 1469598103934665603ull, w;
    for (int i = 0; i < T; i += 8) {
      memcpy(&w, &p[i], 8);
      h = (h ^ w) * 0x9E3779B97F4A7C15ull;
      h ^= h >> 32;
    }
    return h;
  }
};

static std::vector<Prog> LoadSoup(const char *path) {
  FILE *f = fopen(path, "rb");
  uint64_t h[3];
  if (!f || fread(h, 8, 3, f) != 3) { perror(path); exit(1); }
  std::vector<Prog> s(h[1]);
  if (fread(s.data(), T, s.size(), f) != s.size()) { perror(path); exit(1); }
  fclose(f);
  return s;
}

// Hand-written copiers. Reads the same in both directions, because every copy is
// a mirror image. First byte: the badge. The checker copies a neighbour only if
// that neighbour's first byte equals its own badge.
static Prog Planted(bool checker, char badge = 'K') {
  Prog p;
  p.fill('o');
  memcpy(p.data(), checker ? "K=[{.>]" : "Ko[{.>]", 7);
  p[0] = badge;
  for (int i = 0; i < T / 2; i++) p[T - 1 - i] = p[i];
  return p;
}

// Continues a finished map with planted programs, following who descends from
// whom (a child belongs to the line of the neighbour that was copied).
static int Plant(char **v) {
  const std::string who = v[2], out = v[9];
  g_check = !strcmp(v[3], "on");
  const double death = atof(v[4]), mut = atof(v[7]);
  const int epochs = atoi(v[6]);
  std::vector<Prog> cell = LoadSoup(v[8]);
  const int n = cell.size();
  int side = 1;
  while (side * side < n) side++;
  if (side * side != n || (who != "both" && who != "badge" && who != "checker" && who != "twin")) {
    fprintf(stderr, "bad MAP or WHO\n");
    return 1;
  }
  Rng rng(atoll(v[5]));
  enum { kResident, kChecker, kTwin };
  std::vector<uint8_t> occ(n), line(n, kResident), ability(n, 0);
  std::unordered_map<Prog, uint8_t, ProgHash> known;
  auto ability_of = [&](const Prog &p) {
    auto it = known.find(p);
    if (it != known.end()) return it->second;
    if (known.size() > 2000000) known.clear();
    return known[p] = Ability(p);
  };
  long alive = 0;
  for (int i = 0; i < n; i++) alive += occ[i] = !Empty(cell[i]);
  const long each = alive / 100;
  for (int l : {kChecker, kTwin}) {
    if ((l == kChecker && who == "twin") || (l == kTwin && who == "checker")) continue;
    for (long k = 0; k < each;) {
      const int i = rng.below(n);
      if (!occ[i] || line[i] != kResident) continue;
      cell[i] = who != "badge" ? Planted(l == kChecker)
                                : Planted(true, l == kChecker ? 'L' : 'K');
      line[i] = l;
      k++;
    }
  }
  for (int i = 0; i < n; i++) if (occ[i]) ability[i] = ability_of(cell[i]);

  FILE *log = fopen((out + ".csv").c_str(), "w");
  if (!log) { perror(out.c_str()); return 1; }
  fprintf(log, "epoch,alive,resident_copy,resident_free,checker_any,checker_picky,"
               "checker_free,twin_any,twin_picky,twin_free,debris,births\n");
  static const int dx[8] = {-1, 0, 1, -1, 1, -1, 0, 1};
  static const int dy[8] = {-1, -1, -1, 0, 0, 1, 1, 1};
  long births = 0;
  const int every = std::max(1, epochs / 200);
  for (int e = 0;; e++) {
    if (e % every == 0 || e == epochs) {
      long c[3][4] = {};
      alive = 0;
      for (int i = 0; i < n; i++)
        if (occ[i]) { alive++; c[line[i]][ability[i]]++; }
      fprintf(log, "%d,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld\n", e, alive,
              c[0][1] + c[0][2], c[0][0], c[1][1], c[1][2], c[1][0], c[2][1],
              c[2][2], c[2][0], c[0][3] + c[1][3] + c[2][3], births);
      fflush(log);
      births = 0;
    }
    if (e == epochs || alive < 2) break;
    for (int k = 0; k < n; k++) {
      const int a = rng.below(n);
      if (!occ[a]) continue;
      const int d1 = rng.below(8), d2 = (d1 + 1 + rng.below(7)) % 8;
      auto at = [&](int d) {
        return (a / side + dy[d] + side) % side * side + (a % side + dx[d] + side) % side;
      };
      const int b = at(d1), c = at(d2);
      if (!occ[b] || occ[c]) continue;
      Prog child = Birth(cell[a], cell[b]);
      if (Empty(child)) continue;
      for (auto &x : child) if (rng.unit() < mut) x = rng.next() >> 56;
      if (Empty(child)) continue;
      cell[c] = child;
      occ[c] = 1;
      line[c] = line[b];
      ability[c] = ability_of(child);
      births++;
    }
    for (int i = 0; i < n; i++)
      if (occ[i] && rng.unit() < death) { occ[i] = 0; cell[i].fill(0); line[i] = 0; }
  }
  fclose(log);
  FILE *f = fopen((out + ".dat").c_str(), "wb");
  uint64_t h[3] = {(uint64_t)epochs, (uint64_t)n, 1};
  fwrite(h, 8, 3, f);
  fwrite(cell.data(), T, n, f);
  fclose(f);
  f = fopen((out + ".line").c_str(), "wb");
  fwrite(line.data(), 1, n, f);
  fclose(f);
  return 0;
}

// The badge of a copier that checks: the bytes its '=' finds equal while it
// copies its own kind, sorted. Empty if p does not check. p checks if, with '='
// working, it copies its own kind but not noise, and with every '=' blanked it
// copies anything. Needs g_check.
static std::string Badge(const Prog &p) {
  Prog blanked = p;
  for (auto &b : blanked) if (b == '=') b = 'o';
  if (blanked == p || Ability(p) != 2 || Ability(blanked) != 1) return "";
  const Prog m = Mirror(p);
  std::array<bool, 256> seen{};
  for (const Prog *a : {&p, &m})
    for (const Prog *b : {&p, &m}) {
      if (!Copies(*a, *b)) continue;
      uint8_t mem[2 * T] = {};
      memcpy(mem, b->data(), T);
      g_seen = &seen;
      Execute(a->data(), T, mem, T);
      g_seen = nullptr;
    }
  std::string out;
  for (int i = 0; i < 256; i++) if (seen[i]) out += (char)i;
  return out;
}

// One line of OUT.badges.csv.
static void Census(FILE *f, int epoch, const std::vector<Prog> &cell,
                   const std::vector<uint8_t> &occ) {
  static std::unordered_map<Prog, std::pair<uint8_t, std::string>, ProgHash> known;
  if (known.size() > 1000000) known.clear();
  const bool was = g_check;
  g_check = true;
  long copiers = 0, checkers = 0;
  std::map<std::string, long> badges;
  for (size_t i = 0; i < cell.size(); i++) {
    if (!occ[i]) continue;
    auto it = known.find(cell[i]);
    if (it == known.end())
      it = known.emplace(cell[i], std::make_pair((uint8_t)Ability(cell[i]), Badge(cell[i]))).first;
    copiers += CanCopy(it->second.first);
    if (it->second.second.empty()) continue;
    checkers++;
    badges[it->second.second]++;
  }
  g_check = was;
  std::vector<std::pair<long, std::string>> top;
  for (auto &b : badges) top.push_back({-b.second, b.first});
  std::sort(top.begin(), top.end());
  fprintf(f, "%d,%ld,%ld,%zu", epoch, copiers, checkers, badges.size());
  for (size_t k = 0; k < 5; k++) {
    fputc(',', f);
    if (k >= top.size()) { fputc(',', f); continue; }
    for (unsigned char ch : top[k].second) fprintf(f, "%02x", ch);
    fprintf(f, ",%ld", -top[k].first);
  }
  fputc('\n', f);
  fflush(f);
}

// For the two commonest badges X and Y of a map: do their owners copy each
// other, does the badge breed true, and whom do they copy among freeloaders?
static int Pairs(const char *path) {
  g_check = true;
  std::map<std::string, std::vector<Prog>> own;
  std::vector<Prog> idle;
  std::unordered_map<Prog, std::string, ProgHash> known;
  std::unordered_map<Prog, int, ProgHash> ab;
  Rng r(7);
  auto map = LoadSoup(path);
  for (size_t i = map.size(); i > 1; i--) std::swap(map[i - 1], map[r.below(i)]);
  for (const Prog &p : map) {
    if (Empty(p)) continue;
    auto it = known.find(p);
    if (it == known.end()) { it = known.emplace(p, Badge(p)).first; ab[p] = Ability(p); }
    if (!it->second.empty()) own[it->second].push_back(p);
    else if (ab[p] == 0) idle.push_back(p);
  }
  std::vector<std::pair<long, std::string>> top;
  for (auto &b : own) top.push_back({-(long)b.second.size(), b.first});
  std::sort(top.begin(), top.end());
  const size_t cap = 300;
  auto rate = [&](const std::vector<Prog> &a, const std::vector<Prog> &b) {
    long n = 0, k = 0;
    for (size_t i = 0; i < a.size() && i < cap; i++)
      for (size_t j = 0; j < b.size() && j < cap; j += 10, k++) n += Copies(a[i], b[j]);
    return k ? 100.0 * n / k : 0;
  };
  printf("%s freeloaders %zu\n", path, idle.size());
  for (size_t x = 0; x < 2 && x < top.size(); x++) {
    const auto &px = own[top[x].second];
    for (unsigned char ch : top[x].second) printf("  %02x", ch);
    printf(" n=%zu copies", px.size());
    for (size_t y = 0; y < 2 && y < top.size(); y++) printf(" badge%zu %.0f%%", y + 1, rate(px, own[top[y].second]));
    printf(" freeloaders %.0f%%", rate(px, idle));
    long same = 0, n = 0;
    std::map<std::string, int> kids;
    for (size_t i = 0; i < px.size() && i < cap; i++) {
      const Prog c = Birth(px[i], px[i]);
      if (Empty(c)) continue;
      const std::string b = Badge(c);
      n++; same += b == top[x].second; kids[b]++;
    }
    printf("; child keeps badge %ld of %ld\n     ", same, n);
    std::map<Prog, int> count;
    for (auto &p : px) count[p]++;
    const Prog *best = nullptr;
    int bn = 0;
    for (auto &c : count) if (c.second > bn) { bn = c.second; best = &c.first; }
    for (uint8_t b : *best) putchar(b > 32 && b < 127 ? b : '_');
    printf(" (%d alike)\n", bn);
  }
  g_check = false;
  return 0;
}

static int Slackers(const char *path) {
  g_check = true;
  std::unordered_map<Prog, std::pair<bool, std::string>, ProgHash> known;
  std::map<std::string, std::pair<long, long>> by;
  long n = 0, slack = 0;
  for (const Prog &p : LoadSoup(path)) {
    if (Empty(p)) continue;
    auto it = known.find(p);
    if (it == known.end()) {
      if (!CanCopy(Ability(p))) continue;
      it = known.emplace(p, std::make_pair(!Copies(p, p) && !Copies(p, Mirror(p)), Badge(p))).first;
    }
    n++;
    slack += it->second.first;
    auto &b = by[it->second.second];
    b.first++;
    b.second += it->second.first;
  }
  g_check = false;
  std::string top;
  for (auto &b : by)
    if (!b.first.empty() && (top.empty() || b.second.first > by[top].first)) top = b.first;
  printf("%s,%ld,%.1f,", path, n, n ? 100.0 * slack / n : 0);
  for (unsigned char ch : top) printf("%02x", ch);
  printf(",%ld,%.1f\n", top.empty() ? 0 : by[top].first,
         top.empty() ? 0 : 100.0 * by[top].second / by[top].first);
  return 0;
}

static void SaveMap(const std::string &path, int epoch, const std::vector<Prog> &cell) {
  FILE *f = fopen(path.c_str(), "wb");
  uint64_t h[3] = {(uint64_t)epoch, cell.size(), 1};
  fwrite(h, 8, 3, f);
  fwrite(cell.data(), T, cell.size(), f);
  fclose(f);
}

static int Run(char **v, bool trial = false) {
  const bool self = !strcmp(v[2], "self"), mixed = !strcmp(v[3], "mixed");
  if ((!self && strcmp(v[2], "other")) || (!mixed && strcmp(v[3], "map"))) {
    fprintf(stderr, "bad MODE or PLACE\n");
    return 1;
  }
  const double death = atof(v[4]), mut = atof(v[8]);
  const uint64_t seed = atoll(v[5]);
  const int epochs = atoi(v[6]), side = atoi(v[7]), n = side * side;
  const std::vector<Prog> start = LoadSoup(v[9]);
  const std::string out = v[10];
  Rng rng(seed);

  std::vector<Prog> cell(n, Prog{});
  std::vector<uint8_t> occ(n, 0), ability(n, 0);
  // Generations in a row, up to and including this one, that could not copy.
  std::vector<uint32_t> idle(n, 0);
  std::unordered_map<Prog, uint8_t, ProgHash> known;
  auto ability_of = [&](const Prog &p) {
    auto it = known.find(p);
    if (it != known.end()) return it->second;
    if (known.size() > 2000000) known.clear();
    return known[p] = Ability(p);
  };
  for (int i = 0; i < n; i++)
    if (rng.unit() < 0.5) {
      cell[i] = start[rng.below(start.size())];
      if (Empty(cell[i])) continue;
      occ[i] = 1;
      ability[i] = ability_of(cell[i]);
      idle[i] = !CanCopy(ability[i]);
    }

  static const int dx[8] = {-1, 0, 1, -1, 1, -1, 0, 1};
  static const int dy[8] = {-1, -1, -1, 0, 0, 1, 1, 1};
  auto place = [&](int i, int d) {
    if (mixed) return (int)rng.below(n);
    int x = (i % side + dx[d] + side) % side, y = (i / side + dy[d] + side) % side;
    return y * side + x;
  };

  FILE *log = fopen((out + ".csv").c_str(), "w");
  if (!log) { perror(out.c_str()); return 1; }
  fprintf(log, "epoch,alive,copy_any,copy_picky,free,debris,free_gen5,free_gen20,"
               "births,births_free,distinct\n");
  long births = 0, births_free = 0;
  const int every = std::max(1, epochs / 200);
  FILE *badge_log = trial ? fopen((out + ".badges.csv").c_str(), "w") : nullptr;
  if (trial && !badge_log) { perror(out.c_str()); return 1; }
  if (trial) fprintf(badge_log, "epoch,copiers,checkers,badges,badge1,n1,badge2,n2,"
                                "badge3,n3,badge4,n4,badge5,n5\n");
  for (int e = 0; e <= epochs; e++) {
    if (trial && e % 2000 == 0) Census(badge_log, e, cell, occ);
    if (trial && e == 20000) SaveMap(out + ".r20000.dat", e, cell);
    if (e % every == 0) {
      long c[4] = {}, f5 = 0, f20 = 0, alive = 0;
      std::unordered_map<Prog, int, ProgHash> kinds;
      for (int i = 0; i < n; i++)
        if (occ[i]) {
          alive++;
          c[ability[i]]++;
          f5 += ability[i] == 0 && idle[i] >= 5;
          f20 += ability[i] == 0 && idle[i] >= 20;
          kinds[cell[i]]++;
        }
      fprintf(log, "%d,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%zu\n", e, alive, c[1],
              c[2], c[0], c[3], f5, f20, births, births_free, kinds.size());
      fflush(log);
      births = births_free = 0;
      if (alive < 2 || c[1] + c[2] == 0) break;  // nothing left that can copy
    }
    if (e == epochs) break;
    for (int k = 0; k < n; k++) {
      const int a = rng.below(n);
      if (!occ[a]) continue;
      const int d1 = rng.below(8), d2 = (d1 + 1 + rng.below(7)) % 8;
      const int b = place(a, d1), c = place(a, d2);
      if (b == a || !occ[b] || occ[c]) continue;
      const int parent = self ? a : b;
      Prog child = Birth(cell[a], cell[parent]);
      if (Empty(child)) continue;
      for (auto &x : child) if (rng.unit() < mut) x = rng.next() >> 56;
      if (Empty(child)) continue;
      cell[c] = child;
      occ[c] = 1;
      ability[c] = ability_of(child);
      idle[c] = CanCopy(ability[c]) ? 0 : idle[parent] + 1;
      births++;
      births_free += !CanCopy(ability[c]);
    }
    for (int i = 0; i < n; i++)
      if (occ[i] && rng.unit() < death) {
        occ[i] = 0;
        cell[i].fill(0);
        idle[i] = 0;
      }
  }
  fclose(log);
  if (badge_log) fclose(badge_log);
  SaveMap(out + ".dat", epochs, cell);
  FILE *f = fopen((out + ".idle").c_str(), "wb");
  fwrite(idle.data(), 4, n, f);
  fclose(f);
  return 0;
}

// Makes one of two groups rare: see 'rebalance' above. line: 1 rare, 2 common.
static void MakeRare(std::vector<Prog> &cell, const std::vector<int> &group, int side,
                     int rare, bool label, Rng &rng, std::vector<uint8_t> &line) {
  const int n = cell.size(), common = 3 - rare, kBlock = 16;
  std::vector<Prog> donors;
  long left = 0;
  for (int i = 0; i < n; i++) {
    line[i] = group[i] == rare ? 1 : group[i] == common ? 2 : 0;
    if (group[i] == common) donors.push_back(cell[i]);
    left += line[i] == 1;
  }
  const long want = std::lround((left + (long)donors.size()) * 0.1);
  auto donor = [&] { return donors[rng.below(donors.size())]; };
  const int wide = (side + kBlock - 1) / kBlock;
  std::vector<int> block(wide * wide);
  for (size_t k = 0; k < block.size(); k++) block[k] = k;
  for (size_t k = block.size(); k > 1; k--) std::swap(block[k - 1], block[rng.below(k)]);
  for (int b : block)
    for (int y = b / wide * kBlock; y < std::min(side, (b / wide + 1) * kBlock); y++)
      for (int x = b % wide * kBlock; x < std::min(side, (b % wide + 1) * kBlock); x++) {
        const int i = y * side + x;
        if (line[i] != 1 || left <= want) continue;
        cell[i] = donor();
        line[i] = 2;
        left--;
      }
  if (label) for (int i = 0; i < n; i++) if (line[i] == 1) cell[i] = donor();
}

// Logged by nofull, nohalf and watch. First living programs, then events since the
// last reading, by the label of the program that runs. Workers copy their own kind.
static const char *kWatch =
    ",half_rare,full_rare,half_common,full_common"
    ",tries_rare,empty_rare,kin_rare,rival_rare,half_by_rare,full_by_rare,good_rare"
    ",tries_common,empty_common,kin_common,rival_common,half_by_common,full_by_common,good_common";

static int Rebalance(char **v) {
  const std::string arm = v[2], out = v[8];
  const bool purge = v[9] && !strcmp(v[9], "purge"), nofull = v[9] && !strcmp(v[9], "nofull"),
             nohalf = v[9] && !strcmp(v[9], "nohalf"), split = nofull || nohalf || (v[9] && !strcmp(v[9], "watch")),
             inert = split || (v[9] && !strcmp(v[9], "inert"));
  if (v[9] && !purge && !inert) { fprintf(stderr, "bad option\n"); return 1; }
  const double death = atof(v[3]), mut = atof(v[6]);
  const int epochs = atoi(v[5]);
  std::vector<Prog> cell = LoadSoup(v[7]);
  const int n = cell.size();
  int side = 1;
  while (side * side < n) side++;
  if (side * side != n || (arm != "first" && arm != "second" && arm != "label")) {
    fprintf(stderr, "bad MAP or ARM\n");
    return 1;
  }
  g_check = true;
  Rng rng(atoll(v[4]));
  std::unordered_map<Prog, std::string, ProgHash> known;
  auto badge_of = [&](const Prog &p) {
    auto it = known.find(p);
    if (it != known.end()) return it->second;
    if (known.size() > 1000000) known.clear();
    return known[p] = Badge(p);
  };
  std::unordered_map<Prog, uint8_t, ProgHash> can;
  auto ability_of = [&](const Prog &p) {
    auto it = can.find(p);
    if (it != can.end()) return it->second;
    if (can.size() > 2000000) can.clear();
    return can[p] = Ability(p);
  };
  std::unordered_map<Prog, bool, ProgHash> works;
  auto works_itself = [&](const Prog &p) {
    auto it = works.find(p);
    if (it != works.end()) return it->second;
    if (works.size() > 2000000) works.clear();
    return works[p] = CopiesItself(p);
  };
  // 0 worker, 1 half freeloader, 2 full freeloader
  auto kind_of = [&](const Prog &p) { return works_itself(p) ? 0 : CanCopy(ability_of(p)) ? 1 : 2; };
  auto blocked = [&](const Prog &p) {
    if (!split) return !works_itself(p);
    const int k = kind_of(p);
    return (nofull && k == 2) || (nohalf && k == 1);
  };
  long did[3][7] = {};  // tries, empty children, then children of kin, rivals, half, full; children that copy
  std::vector<uint8_t> occ(n), line(n);
  std::map<std::string, long> badges;
  for (int i = 0; i < n; i++)
    if ((occ[i] = !Empty(cell[i])) && !badge_of(cell[i]).empty()) badges[badge_of(cell[i])]++;
  std::string top[2];
  for (auto &t : top) {
    long best = 0;
    for (auto &b : badges) if (b.second > best) { best = b.second; t = b.first; }
    badges.erase(t);
  }
  if (top[1].empty()) { fprintf(stderr, "fewer than two badges\n"); return 1; }
  std::vector<int> group(n, 0);
  for (int i = 0; i < n; i++)
    if (occ[i]) group[i] = badge_of(cell[i]) == top[0] ? 1 : badge_of(cell[i]) == top[1] ? 2 : 0;
  const int rare = arm == "first" ? 1 : 2;
  MakeRare(cell, group, side, rare, arm == "label", rng, line);
  if (purge)
    for (int i = 0; i < n; i++)
      if (occ[i] && !CanCopy(ability_of(cell[i]))) { occ[i] = 0; cell[i].fill(0); line[i] = 0; }

  FILE *log = fopen((out + ".csv").c_str(), "w");
  if (!log) { perror(out.c_str()); return 1; }
  auto hex = [](const std::string &s) {
    std::string h;
    char b[3];
    for (unsigned char ch : s) { snprintf(b, 3, "%02x", ch); h += b; }
    return h;
  };
  fprintf(log, "epoch,alive,checkers,rare_badge,common_badge,rare,common,"
               "rare_label,common_label%s%s\n",
          purge ? ",cannot_copy,copy_any,refused,rare_label_copiers,common_label_copiers"
          : inert ? ",cannot_copy,copy_any,refused,rare_label_copiers,common_label_copiers,uncopyable"
                  : "", split ? kWatch : "");
  long refused = 0;
  static const int dx[8] = {-1, 0, 1, -1, 1, -1, 0, 1};
  static const int dy[8] = {-1, -1, -1, 0, 0, 1, 1, 1};
  for (int e = 0;; e++) {
    if (e % 1000 == 0 || e == epochs) {
      long alive = 0, checkers = 0, by_badge[2] = {}, by_label[3] = {}, kind[4] = {}, copier[3] = {}, dead_end = 0, idle[3][3] = {};
      for (int i = 0; i < n; i++) {
        if (!occ[i]) continue;
        alive++;
        if (inert) dead_end += !works_itself(cell[i]);
        if (split) idle[line[i]][kind_of(cell[i])]++;
        if (purge || inert) {
          const int a = ability_of(cell[i]);
          kind[a]++;
          copier[line[i]] += CanCopy(a);
        }
        const std::string b = badge_of(cell[i]);
        if (b.empty()) continue;
        checkers++;
        by_label[line[i]]++;
        for (int k = 0; k < 2; k++) by_badge[k] += b == top[k];
      }
      fprintf(log, "%d,%ld,%ld,%s,%s,%ld,%ld,%ld,%ld", e, alive, checkers,
              hex(top[rare - 1]).c_str(), hex(top[2 - rare]).c_str(), by_badge[rare - 1],
              by_badge[2 - rare], by_label[1], by_label[2]);
      if (purge || inert) fprintf(log, ",%ld,%ld,%ld,%ld,%ld", kind[0] + kind[3], kind[1], refused,
                         copier[1], copier[2]);
      if (inert) fprintf(log, ",%ld", dead_end);
      if (split) {
        for (int k : {1, 2}) fprintf(log, ",%ld,%ld", idle[k][1], idle[k][2]);
        for (int k : {1, 2}) for (long &x : did[k]) { fprintf(log, ",%ld", x); x = 0; }
      }
      fputc('\n', log);
      refused = 0;
      fflush(log);
    }
    if (e == epochs) break;
    for (int k = 0; k < n; k++) {
      const int a = rng.below(n);
      if (!occ[a]) continue;
      const int d1 = rng.below(8), d2 = (d1 + 1 + rng.below(7)) % 8;
      auto at = [&](int d) {
        return (a / side + dy[d] + side) % side * side + (a % side + dx[d] + side) % side;
      };
      const int b = at(d1), c = at(d2);
      if (!occ[b] || occ[c]) continue;
      if (inert && blocked(cell[b])) { refused++; continue; }
      Prog child = Birth(cell[a], cell[b]);
      long *seen = did[line[a]];
      seen[0]++;
      if (Empty(child)) { seen[1]++; continue; }
      for (auto &x : child) if (rng.unit() < mut) x = rng.next() >> 56;
      if (Empty(child)) { seen[1]++; continue; }
      if (split) {
        const int k = kind_of(cell[b]);
        seen[k ? 3 + k : line[b] == line[a] ? 2 : 3]++;
        seen[6] += CanCopy(ability_of(child));
      }
      if (purge && !CanCopy(ability_of(child))) { refused++; continue; }
      cell[c] = child;
      occ[c] = 1;
      line[c] = line[b];
    }
    for (int i = 0; i < n; i++)
      if (occ[i] && rng.unit() < death) { occ[i] = 0; cell[i].fill(0); line[i] = 0; }
  }
  fclose(log);
  SaveMap(out + ".dat", epochs, cell);
  return 0;
}

static int Trial(char **v) {
  if (strcmp(v[2], "on") && strcmp(v[2], "off")) {
    fprintf(stderr, "bad CHECK\n");
    return 1;
  }
  g_check = !strcmp(v[2], "on");
  char other[] = "other", place[] = "map";
  char *w[] = {v[0], v[1], other, place, v[3], v[4], v[5], v[6], v[7], v[8], v[9]};
  return Run(w, true);
}

static int Badges(const std::string &path) {
  g_check = true;
  const auto s = LoadSoup(path.c_str());
  std::vector<uint8_t> line(s.size(), 0);
  if (FILE *f = fopen((path.substr(0, path.size() - 3) + "line").c_str(), "rb")) {
    if (fread(line.data(), 1, line.size(), f) != line.size()) return 1;
    fclose(f);
  }
  std::map<Prog, int> count;
  for (size_t i = 0; i < s.size(); i++)
    if (!line[i] && !Empty(s[i])) count[s[i]]++;
  long k[4] = {}, freed = 0, copier_has = 0;
  for (auto &x : count) {
    const int a = Ability(x.first);
    k[a] += x.second;
    Prog q = x.first;
    int eq = 0;
    for (auto &b : q) if (b == '=') { b = 'o'; eq = 1; }
    copier_has += CanCopy(a) ? eq * x.second : 0;
    if (a == 2 && Ability(q) == 1) freed += x.second;
  }
  printf("%s copy anything %ld, check %ld (of these, copy anything once '=' is "
         "blanked: %ld), copiers with any '=' %ld, free %ld\n", path.c_str(),
         k[1], k[2], freed, copier_has, k[0]);
  g_check = false;
  return 0;
}

static int Transplant(const char *path) {
  const auto s = LoadSoup(path);
  long k[4] = {}, forward = 0;
  for (const Prog &p : s) {
    k[Ability(p)]++;
    Rng r(7);
    forward += Copies(p, s[r.below(s.size())]);
  }
  printf("%s programs %zu copy_any %ld copy_picky %ld cannot %ld | copies one "
         "given soup-mate %ld\n", path, s.size(), k[1], k[2], k[0] + k[3], forward);
  return 0;
}

// Meets 600 random survivors with each other, all pairs. Prints how often each
// ability class copies each other class, then the most common programs per class.
static int Who(const char *path) {
  std::vector<Prog> alive;
  for (const Prog &p : LoadSoup(path)) if (!Empty(p)) alive.push_back(p);
  if (alive.empty()) { printf("%s nobody alive\n", path); return 0; }
  Rng r(99);
  std::vector<Prog> s;
  for (int i = 0; i < 600; i++) s.push_back(alive[r.below(alive.size())]);
  const char *name[4] = {"free", "any", "picky", "debris"};
  std::vector<int> cls;
  long n[4] = {}, ok[4][4] = {};
  for (const Prog &p : s) n[cls.emplace_back(Ability(p))]++;
  for (size_t i = 0; i < s.size(); i++)
    for (size_t j = 0; j < s.size(); j++)
      ok[cls[i]][cls[j]] += Copies(s[i], s[j]);
  printf("%s free %ld any %ld picky %ld debris %ld\n", path, n[0], n[1],
         n[2], n[3]);
  for (int a = 1; a < 3; a++)
    for (int b = 0; b < 3; b++)
      if (n[a] && n[b])
        printf("  %s copies %s: %.3f\n", name[a], name[b],
               ok[a][b] / (double)(n[a] * n[b]));
  for (int a = 0; a < 4; a++) {
    std::map<Prog, int> count;
    for (const Prog &p : alive) if (Ability(p) == a) count[p]++;
    std::multimap<int, Prog, std::greater<int>> top;
    for (auto &x : count) top.insert({x.second, x.first});
    int k = 0;
    for (auto &x : top) {
      if (k++ == 4) break;
      printf("  %-5s %6d ", name[a], x.first);
      for (uint8_t c : x.second)
        putchar(c && strchr("[]+-.,<>{}", c) ? c : c ? '_' : '0');
      putchar('\n');
    }
  }
  return 0;
}

static Prog Pad(const char *code, uint8_t fill = 'x') {
  Prog p;
  p.fill(fill);
  memcpy(p.data(), code, strlen(code));
  return p;
}

#define CHECK(x) do { if (!(x)) { printf("FAIL line %d: %s\n", __LINE__, #x); \
                                  return 1; } } while (0)

static int Test() {
  Rng r(1);
  Prog b;
  for (int i = 0; i < T; i++) b[i] = i + 128;
  const Prog push = Pad("[{.>]"), pull = Pad("[<,}]"), junk = Pad("");
  CHECK(Birth(push, b) == Mirror(b));   // copies B, mirrored, not itself
  CHECK(Birth(junk, b) == Prog{});      // a program with no code leaves C empty
  CHECK(Copies(push, b) && !Copies(junk, b));
  CHECK(Ability(push) == 1 && Ability(junk) == 0);
  // The pull copier starts on B, whose first byte is not zero, so it runs.
  CHECK(Birth(pull, b) == Mirror(b));
  // A zero in B stops the push copier there: the rest of C stays empty.
  Prog z = b;
  z[10] = 0;
  const Prog cz = Birth(push, z);
  CHECK(cz[63] == b[0] && cz[54] == b[9] && cz[52] == 0 && cz[0] == 0);
  // Neither A nor B can be written, whatever A does.
  for (int k = 0; k < 20000; k++) {
    uint8_t mem[2 * T], before[2 * T];
    Prog a;
    for (auto &x : a) x = "[]+-.,<>{}ab"[r.below(12)];
    for (auto &x : mem) x = r.next();
    memcpy(before, mem, sizeof mem);
    Execute(a.data(), T, mem, T);
    CHECK(!memcmp(mem, before, T));
    ExecuteFast(a.data(), before);
    CHECK(!memcmp(mem, before, sizeof mem));
  }
  // A nearly blank program does not count as copied by an idle neighbour.
  Prog blank{};
  blank[63] = 'x';
  CHECK(!Copies(junk, blank) && Ability(blank) == 3);
  Prog m = b;
  CHECK(Mirror(Mirror(b)) == b && Alike(b, Mirror(b)) == T);
  for (int i = 0; i < T; i++) m[i] = b[(i + 5) % T];
  CHECK(Alike(m, b) == T && Alike(Mirror(m), b) == T);
  // '=': off it changes nothing; on, a checker copies only its own badge.
  const Prog chk = Planted(true), twin = Planted(false);
  Prog badge = b;
  badge[0] = 'K';
  CHECK(chk == Mirror(chk) && Birth(chk, b) == Mirror(b));
  g_check = true;
  CHECK(Birth(chk, b) == Prog{} && Birth(chk, junk) == Prog{});
  CHECK(Birth(chk, badge) == Mirror(badge));
  CHECK(Birth(chk, chk) == chk && Birth(chk, twin) == twin);
  CHECK(Birth(twin, b) == Mirror(b) && Birth(twin, chk) == chk);
  CHECK(Ability(chk) == 2 && Ability(twin) == 1);
  for (int k = 0; k < 20000; k++) {
    uint8_t mem[2 * T], other[2 * T];
    Prog a;
    for (auto &x : a) x = "[]+-.,<>{}==ab"[r.below(14)];
    for (int i = 0; i < 2 * T; i++) mem[i] = r.below(3) ? a[i % T] : r.next();
    memcpy(other, mem, sizeof mem);
    Execute(a.data(), T, mem, T);
    ExecuteFast(a.data(), other);
    CHECK(!memcmp(mem, other, sizeof mem));
  }
  // The badge read from the code is the planted one; a twin has none.
  CHECK(Badge(chk) == "K" && Badge(Planted(true, 'L')) == "L" && Badge(twin).empty());
  CHECK(Badge(push).empty() && Badge(junk).empty());
  // Rebalance: 300 K and 100 L owners on a 32x32 map. Either can be made rare (40
  // left); nothing else is touched; in the label arm all owners end up with K.
  for (int arm = 0; arm < 3; arm++) {
    std::vector<Prog> cell(1024, Prog{});
    std::vector<int> group(1024, 0);
    std::vector<uint8_t> line(1024);
    for (int i = 0; i < 1024; i++) {
      group[i] = i % 5 == 0 && i < 500 ? 2 : i % 5 == 1 || i % 5 == 2 ? (i < 750 ? 1 : 0) : 0;
      cell[i] = group[i] == 1 ? Planted(true) : group[i] == 2 ? Planted(true, 'L') : junk;
    }
    Rng q(5);
    MakeRare(cell, group, 32, arm == 0 ? 1 : 2, arm == 2, q, line);
    long k = 0, l = 0, other = 0, tag = 0;
    for (int i = 0; i < 1024; i++) {
      k += cell[i] == Planted(true);
      l += cell[i] == Planted(true, 'L');
      other += cell[i] == junk;
      tag += line[i] == 1;
      CHECK((group[i] == 0) == (line[i] == 0));
    }
    CHECK(k + l == 400 && other == 624 && tag == 40);
    CHECK((arm == 0 && k == 40) || (arm == 1 && l == 40) || (arm == 2 && l == 0));
  }
  g_check = false;
  printf("all tests passed\n");
  return 0;
}

// Reads 128-byte tapes on stdin, writes them after one stock meeting. Lets the
// interpreter be compared with bin/main and other implementations.
static int Stock() {
  uint8_t t[2 * T];
  while (fread(t, 1, 2 * T, stdin) == 2 * T) {
    Execute(t, 2 * T, t, 0);
    fwrite(t, 1, 2 * T, stdout);
  }
  return 0;
}

int main(int c, char **v) {
  if (c == 11 && !strcmp(v[1], "run")) return Run(v);
  if (c == 10 && !strcmp(v[1], "trial")) return Trial(v);
  if ((c == 9 || c == 10) && !strcmp(v[1], "rebalance")) return Rebalance(v);
  if (c == 10 && !strcmp(v[1], "plant")) return Plant(v);
  if (c == 3 && !strcmp(v[1], "badges")) return Badges(v[2]);
  if (c == 3 && !strcmp(v[1], "pairs")) return Pairs(v[2]);
  if (c == 3 && !strcmp(v[1], "census")) {
    const auto map = LoadSoup(v[2]);
    std::vector<uint8_t> occ;
    for (auto &p : map) occ.push_back(!Empty(p));
    Census(stdout, 0, map, occ);
    return 0;
  }
  if (c == 3 && !strcmp(v[1], "slackers")) return Slackers(v[2]);
  if (c == 3 && !strcmp(v[1], "transplant")) return Transplant(v[2]);
  if (c == 3 && !strcmp(v[1], "who")) return Who(v[2]);
  if (c == 2 && !strcmp(v[1], "test")) return Test();
  if (c == 2 && !strcmp(v[1], "stock")) return Stock();
  fprintf(stderr, "see the usage at the top of the source\n");
  return 1;
}

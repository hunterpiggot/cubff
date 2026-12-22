// E017 follow-up: what is the second kind of copier, and how far is it from the
// first? CPU only. Follows the bff_noheads rules (see bff.inc.h).
//
// Build: g++ -O2 -std=c++17 -pthread experiments/kind_origin.cc -o kind_origin
// Usage: kind_origin START.dat LATER.dat NEW_KIND(push|pull) [SEED]
//
// A program is a working copier of a kind if, run first against 4 random
// partners from its own soup, in at least 3 it (a) runs that copy command 16+
// times and at least 3 times as often as the other one, and (b) leaves the
// partner's half matching its own original bytes in 48+ of 64 places, forwards
// or reversed.
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <random>
#include <string>
#include <thread>
#include <vector>
typedef uint8_t u8;
static const char kCmds[] = "[]+-.,<>{}";
struct Soup {
  std::vector<u8> b;
  size_t n = 0;
  const u8 *p(size_t i) const { return &b[i * 64]; }
};
static Soup Load(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f) { perror(path); exit(1); }
  uint64_t h[3];
  Soup s;
  if (fread(h, 8, 3, f) != 3) exit(1);
  s.n = h[1];
  s.b.resize(s.n * 64);
  if (fread(s.b.data(), 1, s.b.size(), f) != s.b.size()) {
    fprintf(stderr, "%s: short file\n", path);
    exit(1);
  }
  fclose(f);
  printf("%s: %zu programs, epoch %lu\n", path, s.n, (unsigned long)h[2]);
  return s;
}
// used: marks bytes of the first program that ran as a command.
static void Run(u8 *t, int &np, int &nl, bool *used) {
  int h0 = 0, h1 = 0, pc = 0;
  np = nl = 0;
  for (int i = 0; i < 8192; i++) {
    h0 &= 127; h1 &= 127;
    if (used && pc < 64 && t[pc] && strchr(kCmds, t[pc])) used[pc] = true;
    switch (t[pc]) {
      case '<': h0--; break;
      case '>': h0++; break;
      case '{': h1--; break;
      case '}': h1++; break;
      case '+': t[h0]++; break;
      case '-': t[h0]--; break;
      case '.': t[h1] = t[h0]; np++; break;
      case ',': t[h0] = t[h1]; nl++; break;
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
static int Same(const u8 *a, const u8 *b) {
  int f = 0, r = 0;
  for (int i = 0; i < 64; i++) { f += a[i] == b[i]; r += a[i] == b[63 - i]; }
  return std::max(f, r);
}
enum { kNone = 0, kPush = 1, kPull = 2 };
struct Res { int kind = 0; bool into_partner = false, into_self = false; };
static Res Meet(const u8 *x, const u8 *y, bool *used = nullptr) {
  u8 t[128];
  memcpy(t, x, 64); memcpy(t + 64, y, 64);
  int np, nl;
  Run(t, np, nl, used);
  Res r;
  if (np >= 16 && np >= 3 * nl) r.kind = kPush;
  if (nl >= 16 && nl >= 3 * np) r.kind = kPull;
  const bool alike = Same(x, y) >= 48;
  r.into_partner = !alike && Same(t + 64, x) >= 48;
  r.into_self = !alike && Same(t, y) >= 48;
  return r;
}
// 0 = not a working copier, else its kind.
static int Copier(const u8 *x, const u8 *const *partners) {
  int c[3] = {0, 0, 0};
  for (int k = 0; k < 4; k++) {
    Res r = Meet(x, partners[k]);
    if (r.into_partner) c[r.kind]++;
    if (k == 1 && !c[1] && !c[2]) return 0;
  }
  return c[1] >= 3 ? kPush : c[2] >= 3 ? kPull : 0;
}
template <class F> static void Par(size_t n, F f) {
  std::atomic<size_t> next{0};
  std::vector<std::thread> th;
  for (unsigned k = 0; k < std::max(1u, std::thread::hardware_concurrency()); k++)
    th.emplace_back([&] { for (size_t i; (i = next++) < n;) f(i); });
  for (auto &t : th) t.join();
}
static uint64_t Mix(uint64_t z) {
  z += 0x9e3779b97f4a7c15ull;
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
  return z ^ (z >> 31);
}
static uint64_t g_seed;
static void Partners(const Soup &s, uint64_t salt, const u8 **out) {
  for (int k = 0; k < 4; k++) out[k] = s.p(Mix(g_seed * 1000003 + salt * 4 + k) % s.n);
}
static std::vector<int> Classify(const Soup &s, const char *name) {
  std::vector<int> kind(s.n);
  std::vector<u8> one(s.n);  // kind*4 + into_partner*2 + into_self, 1 meeting
  Par(s.n, [&](size_t i) {
    const u8 *p[4];
    Partners(s, i, p);
    kind[i] = Copier(s.p(i), p);
    Res r = Meet(s.p(i), p[0]);
    one[i] = r.kind * 4 + r.into_partner * 2 + r.into_self;
  });
  size_t c[3] = {0}, k[3] = {0}, ip[3] = {0}, is[3] = {0};
  for (size_t i = 0; i < s.n; i++) {
    c[kind[i]]++;
    int q = one[i] / 4;
    k[q]++; ip[q] += (one[i] >> 1) & 1; is[q] += one[i] & 1;
  }
  printf("%s: working copiers push %zu, pull %zu, neither %zu\n", name, c[1], c[2], c[0]);
  for (int q = 1; q < 3; q++)
    if (k[q])
      printf("  meetings run by %s: %zu, wrote itself into the partner %.1f%%, was overwritten by the partner %.1f%%\n",
             q == 1 ? "push" : "pull", k[q], 100. * ip[q] / k[q], 100. * is[q] / k[q]);
  return kind;
}
static std::string Code(const Soup &s, size_t i) {
  bool used[64] = {};
  const u8 *p[4];
  Partners(s, i, p);
  Meet(s.p(i), p[0], used);
  std::string r;
  for (int j = 0; j < 64; j++) if (used[j]) r += (char)s.p(i)[j];
  return r;
}
static std::string Swap(std::string c) {
  for (char &x : c) {
    const char *a = "<>{}.,", *b = "{}<>,.";
    if (const char *q = strchr(a, x)) x = b[q - a];
  }
  return c;
}
static int Edit(const std::string &a, const std::string &b) {
  std::vector<int> d(b.size() + 1);
  for (size_t j = 0; j <= b.size(); j++) d[j] = j;
  for (size_t i = 1; i <= a.size(); i++) {
    int prev = d[0]; d[0] = i;
    for (size_t j = 1; j <= b.size(); j++) {
      int t = d[j];
      d[j] = std::min({d[j] + 1, d[j - 1] + 1, prev + (a[i - 1] != b[j - 1])});
      prev = t;
    }
  }
  return d[b.size()];
}
static std::vector<size_t> Pick(const std::vector<int> &kind, int want, size_t m, uint64_t salt) {
  std::vector<size_t> v;
  for (size_t i = 0; i < kind.size(); i++) if (kind[i] == want) v.push_back(i);
  std::mt19937_64 r(g_seed + salt);
  std::shuffle(v.begin(), v.end(), r);
  if (v.size() > m) v.resize(m);
  return v;
}
static void TopCode(const Soup &s, const std::vector<size_t> &ids, const char *name) {
  std::map<std::string, int> m;
  for (size_t i : ids) m[Code(s, i)]++;
  std::vector<std::pair<int, std::string>> v;
  for (auto &x : m) v.push_back({x.second, x.first});
  std::sort(v.rbegin(), v.rend());
  printf("%s: %zu sampled, commands that ran, most common:\n", name, ids.size());
  for (size_t k = 0; k < v.size() && k < 5; k++)
    printf("  %5.1f%%  %s\n", 100. * v[k].first / ids.size(), v[k].second.c_str());
}
// Nearest program in ref: fewest differing bytes out of 64, both directions.
static void Nearest(const Soup &s, const std::vector<size_t> &ids, const Soup &ref,
                    const std::vector<int> &rk, int want, const char *name) {
  std::vector<size_t> pool;
  for (size_t i = 0; i < ref.n; i++) if (want < 0 || rk[i] == want) pool.push_back(i);
  if (ids.empty() || pool.empty()) { printf("%s: none\n", name); return; }
  std::vector<int> d(ids.size());
  Par(ids.size(), [&](size_t k) {
    int best = 0;
    for (size_t j : pool)
      if (ref.p(j) != s.p(ids[k])) best = std::max(best, Same(s.p(ids[k]), ref.p(j)));
    d[k] = 64 - best;
  });
  std::sort(d.begin(), d.end());
  printf("%s: differing bytes min %d, median %d, max %d (pool %zu)\n", name, d[0],
         d[d.size() / 2], d.back(), pool.size());
}
// Every innermost [...] in every program, run or not, commands only. Counts the
// programs that hold each loop with a copy command, so dormant copies show up.
static void Loops(const Soup &s, const char *name) {
  std::map<std::string, size_t> m;
  for (size_t i = 0; i < s.n; i++) {
    std::map<std::string, int> seen;
    std::string cur;
    bool open = false;
    for (int j = 0; j < 64; j++) {
      const u8 c = s.p(i)[j];
      if (!c || !strchr(kCmds, c)) continue;
      if (c == '[') { open = true; cur.clear(); }
      else if (c == ']') { if (open) seen[cur] = 1; open = false; }
      else if (open) cur += (char)c;
    }
    for (auto &x : seen)
      if (x.first.find_first_of(".,") != std::string::npos) m[x.first]++;
  }
  std::vector<std::pair<size_t, std::string>> v;
  for (auto &x : m) v.push_back({x.second, x.first});
  std::sort(v.rbegin(), v.rend());
  printf("%s: programs holding each copy loop, run or not:\n ", name);
  for (size_t k = 0; k < v.size() && k < 10; k++) printf(" [%s] %zu", v[k].second.c_str(), v[k].first);
  printf("\n  exact mirror loops: [{.>] %zu, [<,}] %zu\n", m["{.>"], m["<,}"]);
}
int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: START.dat LATER.dat push|pull [SEED]\n"); return 2; }
  g_seed = argc > 4 ? atoll(argv[4]) : 1;
  const int nk = !strcmp(argv[3], "push") ? kPush : kPull, ok = 3 - nk;
  Soup a = Load(argv[1]), b = Load(argv[2]);
  auto ka = Classify(a, "start"), kb = Classify(b, "later");
  auto old0 = Pick(ka, ok, 1000, 1), old1 = Pick(kb, ok, 1000, 2);
  auto new1 = Pick(kb, nk, 1000, 3), new0 = Pick(ka, nk, 1000, 4);
  TopCode(a, old0, "old kind, start");
  TopCode(a, new0, "new kind, start");
  TopCode(b, old1, "old kind, later");
  TopCode(b, new1, "new kind, later");
  Loops(a, "start");
  Loops(b, "later");
  // Code edits from each new copier to its closest old copier, as is and with
  // the two heads swapped (< > . with { } ,).
  if (!new1.empty() && !old1.empty()) {
    std::vector<std::string> o;
    for (size_t i : old0) o.push_back(Code(a, i));
    std::vector<int> d1(new1.size()), d2(new1.size()), d3(old1.size());
    Par(new1.size(), [&](size_t k) {
      std::string c = Code(b, new1[k]), w = Swap(c);
      d1[k] = d2[k] = 999;
      for (auto &x : o) { d1[k] = std::min(d1[k], Edit(c, x)); d2[k] = std::min(d2[k], Edit(w, x)); }
    });
    Par(old1.size(), [&](size_t k) {
      std::string c = Code(b, old1[k]);
      d3[k] = 999;
      for (auto &x : o) d3[k] = std::min(d3[k], Edit(c, x));
    });
    for (auto *d : {&d1, &d2, &d3}) std::sort(d->begin(), d->end());
    printf("command edits to the nearest old copier at the start (median): new kind as is %d, new kind with heads swapped %d, old kind %d\n",
           d1[d1.size() / 2], d2[d2.size() / 2], d3[d3.size() / 2]);
  }
  new1.resize(std::min<size_t>(new1.size(), 200));
  old1.resize(std::min<size_t>(old1.size(), 200));
  Nearest(b, new1, a, ka, ok, "new kind later -> old kind start");
  Nearest(b, new1, a, ka, nk, "new kind later -> new kind start");
  Nearest(b, new1, a, ka, kNone, "new kind later -> non-copiers start");
  Nearest(b, old1, a, ka, ok, "old kind later -> old kind start");
  // How many random letter changes turn an old copier into a working new one?
  u8 val[11];
  memcpy(val, kCmds, 10);
  val[10] = 'x';  // stands for every byte that is not a command
  const size_t m1 = std::min<size_t>(old0.size(), 300);
  std::vector<int> hit(m1);
  std::map<std::string, int> how;
  std::vector<std::string> ex(m1);
  Par(m1, [&](size_t k) {
    const u8 *p[4];
    Partners(a, 7000000 + k, p);
    u8 x[64];
    for (int i = 0; i < 64; i++)
      for (int v = 0; v < 11; v++) {
        memcpy(x, a.p(old0[k]), 64);
        if (x[i] == val[v]) continue;
        char from = strchr(kCmds, x[i]) && x[i] ? x[i] : 'x';
        if (v == 10 && from == 'x') continue;
        x[i] = val[v];
        if (Copier(x, p) == nk) { hit[k]++; ex[k] = std::string(1, from) + "->" + (char)val[v]; }
      }
  });
  size_t any = 0;
  for (size_t k = 0; k < m1; k++) if (hit[k]) { any++; how[ex[k]]++; }
  printf("one change: %zu of %zu old copiers have at least one\n", any, m1);
  for (auto &x : how) printf("  %s in %d\n", x.first.c_str(), x.second);
  const size_t m2 = std::min<size_t>(old0.size(), 24);
  const size_t draws = 15000;
  std::atomic<size_t> h2{0}, h3{0};
  std::vector<int> any2(m2), any3(m2);
  Par(m2 * 2, [&](size_t q) {
    const size_t k = q / 2;
    const int nch = 2 + q % 2;
    std::mt19937_64 r(g_seed * 77 + q);
    const u8 *p[4];
    Partners(a, 8000000 + k, p);
    u8 x[64];
    for (size_t d = 0; d < draws; d++) {
      memcpy(x, a.p(old0[k]), 64);
      for (int c = 0; c < nch; c++) x[r() % 64] = val[r() % 11];
      if (Copier(x, p) == nk) { (nch == 2 ? h2 : h3)++; (nch == 2 ? any2 : any3)[k] = 1; }
    }
  });
  int s2 = 0, s3 = 0;
  for (size_t k = 0; k < m2; k++) { s2 += any2[k]; s3 += any3[k]; }
  printf("two random changes: %zu hits in %zu tries, in %d of %zu programs\n", h2.load(), m2 * draws, s2, m2);
  printf("three random changes: %zu hits in %zu tries, in %d of %zu programs\n", h3.load(), m2 * draws, s3, m2);
}

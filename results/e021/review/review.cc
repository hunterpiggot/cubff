// Read-only review of E021's 54 real start maps (after the 10% cut).
#define main scout_main
#include "neighbour_copy_scout.cc"
#undef main
int main(int c, char **v) {  // ARM SEED MAP NAME
  g_check = true;
  std::string arm = v[1];
  Rng rng(atoll(v[2]));
  auto cell = LoadSoup(v[3]);
  const int n = cell.size(); int side = 1; while (side * side < n) side++;
  std::unordered_map<Prog, std::string, ProgHash> kb; std::unordered_map<Prog, int, ProgHash> kk;
  auto badge = [&](const Prog &p) { auto i = kb.find(p); return i != kb.end() ? i->second : kb[p] = Badge(p); };
  auto kind = [&](const Prog &p) { auto i = kk.find(p); return i != kk.end() ? i->second : kk[p] = CopiesItself(p) ? 0 : CanCopy(Ability(p)) ? 1 : 2; };
  std::map<std::string, long> bs; std::vector<uint8_t> occ(n), line(n);
  for (int i = 0; i < n; i++) if ((occ[i] = !Empty(cell[i])) && !badge(cell[i]).empty()) bs[badge(cell[i])]++;
  std::string top[2];
  for (auto &t : top) { long best = 0; for (auto &b : bs) if (b.second > best) { best = b.second; t = b.first; } bs.erase(t); }
  std::vector<int> g(n, 0);
  for (int i = 0; i < n; i++) if (occ[i]) g[i] = badge(cell[i]) == top[0] ? 1 : badge(cell[i]) == top[1] ? 2 : 0;
  const int rare = arm == "first" ? 1 : 2;
  MakeRare(cell, g, side, rare, false, rng, line);
  long k[3][3] = {}; std::vector<Prog> by[3], full;
  for (int i = 0; i < n; i++) if (occ[i]) { k[line[i]][kind(cell[i])]++; by[line[i]].push_back(cell[i]); if (!line[i] && kind(cell[i]) == 2) full.push_back(cell[i]); }
  printf("%s,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld,%ld", v[4], k[1][0], k[1][1], k[1][2], k[2][0], k[2][1], k[2][2], k[0][0], k[0][1], k[0][2]);
  Rng q(99); const int N = 20000;
  auto pick = [&](const std::vector<Prog> &x) -> const Prog & { return x[q.below(x.size())]; };
  // children: what a random member of group G (any of its programs runs) makes of a random member of group H
  auto kids = [&](int G, const std::vector<Prog> &H, double *o) {
    long e = 0, t[3] = {}, same = 0;
    for (int i = 0; i < N; i++) {
      const Prog &a = pick(by[G]), &b = pick(H); Prog ch = Birth(a, b);
      if (Empty(ch)) { e++; continue; }
      for (auto &x : ch) if (q.unit() < 1.0 / 4096) x = q.next() >> 56;
      const int kd = kind(ch); t[kd]++;
      same += Alike(ch, b) >= 48;
    }
    o[0] = 100.0 * (N - e) / N; const double d = std::max<long>(1, N - e);
    o[1] = 100 * t[0] / d; o[2] = 100 * t[1] / d; o[3] = 100 * t[2] / d; o[4] = 100.0 * same / N;
  };
  double o[5];
  for (int G : {1, 2}) { kids(G, by[G], o); printf(",%.1f,%.1f,%.1f,%.1f,%.1f", o[0], o[1], o[2], o[3], o[4]); }
  for (int G : {1, 2}) { kids(G, by[3 - G], o); printf(",%.1f,%.1f", o[0], o[4]); }
  for (int G : {1, 2}) { kids(G, full, o); printf(",%.1f,%.1f", o[0], o[4]); }
  // neighbours of rare and common members on the real map: kin, rival, other-half, full
  static const int dx[8] = {-1, 0, 1, -1, 1, -1, 0, 1}, dy[8] = {-1, -1, -1, 0, 0, 1, 1, 1};
  for (int G : {1, 2}) {
    long z[5] = {}, tot = 0;
    for (int i = 0; i < n; i++) if (occ[i] && line[i] == G) for (int d = 0; d < 8; d++) {
      const int b = (i / side + dy[d] + side) % side * side + (i % side + dx[d] + side) % side;
      if (!occ[b]) continue; tot++;
      z[line[b] == G ? 0 : line[b] ? 1 : kind(cell[b]) == 2 ? 2 : 3]++;
    }
    for (int j = 0; j < 4; j++) printf(",%.1f", 100.0 * z[j] / tot);
  }
  puts("");
}

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <random>
#include <algorithm>
#include <fstream>
typedef unsigned char u8;
static void run(u8*t,int&np,int&nl){int h0=0,h1=0,pc=0;np=nl=0;
 for(int i=0;i<8192;i++){h0&=127;h1&=127;switch(t[pc]){
 case'<':h0--;break;case'>':h0++;break;case'{':h1--;break;case'}':h1++;break;
 case'+':t[h0]++;break;case'-':t[h0]--;break;
 case'.':t[h1]=t[h0];np++;break;case',':t[h0]=t[h1];nl++;break;
 case'[':if(!t[h0]){int s=1;pc++;for(;pc<128&&s>0;pc++){if(t[pc]==']')s--;if(t[pc]=='[')s++;}pc--;if(s)pc=128;}break;
 case']':if(t[h0]){int s=1;pc--;for(;pc>=0&&s>0;pc--){if(t[pc]==']')s++;if(t[pc]=='[')s--;}pc++;if(s)pc=-1;}break;}
 if(pc<0)break;pc++;if(pc>=128)break;}}
int main(int c,char**v){int mode=atoi(v[3]);int seed=atoi(v[4]);int E=atoi(v[5]);double mut=atof(v[6]);double fa=atof(v[7]);int N=atoi(v[8]);
 // fa: starting share of first soup
 std::vector<u8> S[2];for(int k=0;k<2;k++){std::ifstream f(v[1+k],std::ios::binary);std::vector<char>b((std::istreambuf_iterator<char>(f)),{});S[k].assign(b.begin()+24,b.end());}
 std::mt19937_64 r(seed);std::vector<u8>P(N*64);std::vector<int>o(N);
 for(int i=0;i<N;i++){int k=i<fa*N?0:1;int j=r()%(S[k].size()/64);memcpy(&P[i*64],&S[k][j*64],64);o[i]=i;}
 double T=0.5*(N/2); double A=T/2,B=T/2; std::uniform_real_distribution<double>U(0,1);
 double gm=mut>0?1.0/log(1-mut):0;long next=mut>0?(long)(log(U(r))*gm):-1;
 long wp=0,wl=0,wb=0,sp=0,sl=0;long acc=0;
 for(int e=1;e<=E;e++){std::shuffle(o.begin(),o.end(),r);
  if(mut>0){long L=(long)N*64;while(next<L){P[next]=r()&255;next+=1+(long)(log(U(r))*gm);}next-=L;}
  double a=mode==1?T:T/2,b=T/2; if(mode==3){a=A;b=B;} double dA=0;
  for(int i=0;i<N/2;i++){u8 t[128];u8*x=&P[o[2*i]*64],*y=&P[o[2*i+1]*64];memcpy(t,x,64);memcpy(t+64,y,64);int np,nl;run(t,np,nl);
   int use=0;if(np+nl>=16){if(np>=3*nl)use=1;else if(nl>=3*np)use=2;else use=3;}
   bool ok=true;
   if(mode&&use){ if(mode==1){ok=a>=1;if(ok)a--;}
     else{ bool na=use&1,nb=use&2; ok=(!na||a>=1)&&(!nb||b>=1); if(ok){if(na){a--;dA-=1;}if(nb){b--;dA+=1;}} } }
   if(use==1)wp++;if(use==2)wl++;if(use==3)wb++;
   if(ok){memcpy(x,t,64);memcpy(y,t+64,64);} }
  if(mode==3){A+=dA;B-=dA;}
  acc++;if(e%(E/10)==0||e==E/50){double q=acc*(N/2.);printf("m%d s%d e%d push %.3f pull %.3f both %.3f A %.0f B %.0f\n",mode,seed,e,wp/q,wl/q,wb/q,A,B);fflush(stdout);wp=wl=wb=0;acc=0;}
 }}

// Appended to the actual MarbleContrastAf code by test-stream-af.py.
using namespace controls;
struct Rig {
 Test af;
 CameraLens lens;
 ControlList request,meta;
 Rig(){af.init(&lens,{0,0,9216,6944}); assert(af.start()==0); request.mode=AfModeContinuous;}
 ~Rig(){af.stop();assert(!lens.active);}
 void queue(){af.queue(request);}
 void step(double v,int ms=110,int lag=0) {
  simulated+=ms*1000000LL;
  meta.timestamp=simulated-lag*1000000LL;
  FrameBuffer frame{v};af.complete({},&frame,&meta);
 }
 void stable(){queue();step(.01);step(.011,34);assert(!af.warming_ && af.index_==1);}
 void finish(bool good=true) {
  int frames=0;
  while (af.scanning_) {
   queue();
   const double score=.011/(1+std::pow((lens.current-512)/130.,2));
   step(af.phase_==2 && !good && af.samples_==1 ? .0001 : score);
   assert(++frames<=18);
  }
  assert(af.validFocus_==good);
  assert(meta.state==(good?AfStateFocused:AfStateFailed));
 }
};
int main() {
 int tests=0;
 for(double high: {.398122,.151136,2.5}) for (bool dark:{false,true}) {
  Rig r;r.queue();r.step(high);if(dark)r.step(0,34);
  r.step(.010,34);assert(r.af.index_==0 && r.af.bestScore_==0);
  r.step(.011,34);assert(r.af.index_==1 && r.af.bestScore_==.011);r.finish();++tests;
 }
 for (int n=1;n<=6;++n) for (bool good:{true,false}) {
  Rig r;r.stable();
  while(int(r.af.index_)<n){r.queue();r.step(.011/(1+std::pow((r.lens.current-512)/130.,2)));}
  const auto start=r.af.scanStarted_;
  const auto prior=r.af.index_;
  r.request.trig=AfTriggerStart;r.queue();r.queue();
  assert(r.af.scanId_==1 && r.af.index_==prior && r.af.locked_ && start==r.af.scanStarted_);
  r.finish(good);assert(r.meta.pause==AfPauseStatePaused);
  r.request.trig=AfTriggerCancel;r.queue();assert(!r.af.locked_);++tests;
 }
 {Rig r;r.stable();r.request.windows=std::vector<Rectangle>{{42,16,128,128}};
  r.request.trig=AfTriggerStart;r.queue();assert(r.af.scanId_==2 && r.af.index_==0 && r.af.locked_);++tests;}
 {Rig r;r.request.trig=AfTriggerStart;r.request.windows=std::vector<Rectangle>{{2,8,100,130}};
  r.queue();assert(r.af.scanId_==1 && r.af.locked_);r.request.trig.reset();r.request.mode=AfModeAuto;
  r.queue();assert(r.af.scanId_==1 && r.af.locked_);r.request.windows=std::vector<Rectangle>{{1,2,120,140}};
  r.queue();assert(r.af.scanId_==2 && r.af.index_==0);++tests;}
 {Rig r;r.stable();r.finish();int p=r.af.lastGoodDac_;r.af.stop();assert(!r.af.validFocus_);
  assert(!r.af.start());r.queue();assert(r.af.scanning_ && r.lens.current==p && !r.af.validFocus_);++tests;}
 {Rig r;r.queue();r.step(.6,40);r.request.trig=AfTriggerCancel;r.queue();
  r.step(.01,25);assert(r.af.warmFrames_==0);r.step(.011,45);
  r.step(.011,0);assert(r.af.warmFrames_==1);r.step(.011,35,80);assert(r.af.warmFrames_==1);
  r.step(.011,34);assert(!r.af.warming_);++tests;}
 {Rig r;r.queue();for(int i=0;i<32;++i) r.step(i%2?.02:.2,34);
  assert(!r.af.validFocus_ && r.meta.state==AfStateFailed);++tests;}
 {Rig r;r.queue();for(int i=0;i<22;++i){r.queue();r.step(0);}assert(!r.af.validFocus_ && r.meta.state==AfStateFailed);++tests;}
 {Rig r;r.stable();simulated+=1600000000LL;r.request.trig=AfTriggerStart;r.queue();
  assert(r.af.scanId_==2 && r.af.index_==0);++tests;}
 {Rig r;r.lens.error=true;r.queue();assert(!r.af.scanning_ && r.af.state_==AfStateFailed);++tests;}
 {Rig r;r.request.mode=AfModeManual;r.request.pos=16.0f;r.queue();
  assert(r.lens.current==1023 && !r.af.scanning_);++tests;}
 {Rig r;r.af.stop();r.af.lens_=nullptr;assert(!r.af.start());r.queue();r.step(.3);assert(!r.lens.active && r.lens.calls==0);++tests;}
 std::printf("%d\n",tests);
}

"""Runs the app's isolation model over a song the way the app does it (same windows, same cross-fade) and writes the guitar."""
import sys,numpy as np,onnxruntime as ort,soundfile as sf
N=343980; O=N//4; S=N-O
x,sr=sf.read(sys.argv[2],dtype='float32',always_2d=True); x=x.T; total=x.shape[1]
o=ort.SessionOptions(); o.graph_optimization_level=ort.GraphOptimizationLevel.ORT_DISABLE_ALL; o.intra_op_num_threads=4
s=ort.InferenceSession(sys.argv[1],o,providers=['CPUExecutionProvider']); print('LAB inputs',[(i.name,i.shape,i.type) for i in s.get_inputs()],'outputs',[(i.name,i.shape) for i in s.get_outputs()])
w=np.ones(N,np.float32); f=np.arange(O)/(O-1); w[:O]=f; w[N-O:]=1-f
out=np.zeros((2,total),np.float64); W=np.zeros(total); a=0; k=0
while True:
    c=min(N,total-a); m=np.zeros((1,2,N),np.float32); m[0,:,:c]=x[:,a:a+c]; y=s.run(None,{s.get_inputs()[0].name:m})[0][0]; print('LAB window',k,'sum of stems against the mix',round(float(np.sqrt(((y.sum(0)-m[0])**2).mean()/(m**2).mean())),3),flush=True)
    v=w.copy()
    if k==0: v[:O]=1
    if c<=S or a+S>=total: v[N-O:]=1
    out[:,a:a+c]+=y[4][:,:c]*v[:c]; W[a:a+c]+=v[:c]
    if c<=S: break
    a+=S; k+=1
    if a>=total: break
sf.write(sys.argv[3],np.clip((out/np.maximum(W,1e-8)).T,-1,1).astype(np.float32),sr,subtype='PCM_16')

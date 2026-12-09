const fs=require('fs'),zlib=require('zlib');
exports.read=function(p){const d=fs.readFileSync(p);let i=8,idat=[],w,h,bd,ct,pal;
 while(i<d.length){const n=d.readUInt32BE(i),t=d.toString('latin1',i+4,i+8),c=d.subarray(i+8,i+8+n);
  if(t==='IHDR'){w=c.readUInt32BE(0);h=c.readUInt32BE(4);bd=c[8];ct=c[9];}
  if(t==='PLTE')pal=c; if(t==='IDAT')idat.push(c); i+=12+n;}
 const raw=zlib.inflateSync(Buffer.concat(idat));const ch={0:1,2:3,3:1,4:2,6:4}[ct];const st=w*ch;const out=new Uint8Array(w*h);let prev=new Uint8Array(st),p0=0;
 for(let y=0;y<h;y++){const f=raw[p0++];const line=new Uint8Array(st);
  for(let x=0;x<st;x++){const a=x>=ch?line[x-ch]:0,b=prev[x],c=x>=ch?prev[x-ch]:0;let v=raw[p0+x];
   if(f===1)v+=a;else if(f===2)v+=b;else if(f===3)v+=(a+b)>>1;else if(f===4){const pa=Math.abs(b-c),pb=Math.abs(a-c),pc=Math.abs(a+b-2*c);v+=(pa<=pb&&pa<=pc)?a:(pb<=pc?b:c);}
   line[x]=v&255;}
  p0+=st;for(let x=0;x<w;x++){out[y*w+x]=ct===3?pal[line[x]*3]:line[x*ch];}prev=line;}
 return{w,h,g:out};};

"use strict";
const fs=require("node:fs"),path=require("node:path");
function verify(html){
 let js=html.split("<script>")[1].split("</script>")[0];new Function(js);
 let {DATA,makeWorld,createEngine}=new Function(js.slice(0,js.lastIndexOf("runUI(makeWorld"))+";return {DATA,makeWorld,createEngine}")();
 let w=makeWorld(DATA.districts),E=createEngine(w,DATA.scenarios,DATA.catalog,DATA.districts,()=>.24),s=E.fresh(),tests=[];
 function check(name,v){tests.push({name,pass:!!v});if(!v)throw Error(name)}
 check("Starter budget, fleet and district",s.balance===50000&&s.units.length===3&&s.unlocked.length===1);
 check("Distinct starter positions",new Set(s.units.map(u=>u.n)).size===3);E.tick(s,1);check("Autonomous patrol",s.units[0].state==="Patrolling"&&s.units[0].route.length>0);
 check("Purchase, custom name/callsign and balance",!E.buy(s,"patrol","Central","ALPHA-02")&&s.balance===32000&&s.units[3].sign==="ALPHA-02");
 check("Duplicate callsign",!!E.buy(s,"patrol","Duplicate","ALPHA-02"));check("Insufficient funds",!!E.buy(s,"ambulance","New","MEDIC-02"));
 check("Squad creation and exclusive membership",!E.squad(s,"Central",[1,4],1)&&!!E.squad(s,"Other",[1],1));
 let c=E.spawn(s,2);check("Location lock",!!E.dispatch(s,c,s.units[0]));E.answer(s,c);c.trace=12;s.nextCall=1e6;for(let i=0;i<130;i++)E.tick(s,.1);check("Timed tracing",c.located);check("Road dispatch",!E.dispatch(s,c,s.units[0]));
 let c2=E.spawn(s,2);E.answer(s,c2);E.ask(s,c2,"location");check("Busy unit cannot be reused",!!E.dispatch(s,c2,s.units[0]));E.dispatch(s,c2,s.units[3]);
 for(let i=0;i<1300;i++)E.tick(s,.1);check("Simultaneous calls resolve",s.completed===2&&s.units.every(u=>!u.caseId));
 let med=E.spawn(s,0);E.answer(s,med);E.ask(s,med,"location");E.dispatch(s,med,s.units[1]);let transported=false;for(let i=0;i<1400;i++){E.tick(s,.1);if(s.units[1].state==="Transporting")transported=true}check("Ambulance transport and handover",transported&&s.history.some(h=>h.id===med.id&&h.ok));
 check("Shift funding and costs",!!s.shiftReport&&s.shiftReport.operating>0&&s.shift>1);check("Career advancement and expansion",s.level>=2&&!E.expand(s,1)&&s.unlocked.includes(1));
 let saved=JSON.parse(JSON.stringify(s));check("Save roundtrip",E.valid(saved)&&saved.balance===s.balance&&saved.units.length===4&&saved.squads[0].name==="Central");check("Corrupted save rejected",!E.valid({version:10,time:1,balance:1,units:[],stations:[]}));
 check("Connected city",w.zones.every(z=>E.path(w.zones[0].station,z.station)));check("Closed-road routing",!!E.path(w.zones[0].station,w.zones[1].station,w.edges[0].id));
 let s2=E.fresh(),c3=E.spawn(s2,3);E.answer(s2,c3);E.ask(s2,c3,"location");check("Mutual aid debits balance",!E.aid(s2,c3)&&s2.balance===48500);
 check("Exhausted crew unavailable",(s2.units[0].fatigue=99,!E.ready(s2.units[0])));check("50 scenarios and embedded V9 voice sets",DATA.scenarios.length===50&&DATA.voices.length===30&&DATA.extra.length===30);
 let falseCase=E.spawn(s2,8);E.answer(s2,falseCase);E.ask(s2,falseCase,"location");check("False alarm requires details",!!E.closeFalse(s2,falseCase));E.ask(s2,falseCase,0);check("Verified false alarm resolution",!E.closeFalse(s2,falseCase));
 let s3=E.fresh();s3.nextCall=1e6;for(let i=0;i<3600;i++)E.tick(s3,1);check("One simulated hour remains coherent",E.valid(s3)&&s3.units.every(u=>Number.isFinite(u.x)&&Number.isFinite(u.y)&&u.fuel>=0)&&s3.shift===16);
 return {syntax:true,tests,world:{nodes:w.nodes.length,roads:w.edges.length,districts:w.zones.length}};
}
const result=verify(fs.readFileSync(path.join(__dirname,"Nightwatch-Boroughs-V10.html"),"utf8"));console.log(JSON.stringify(result,null,2));

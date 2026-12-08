import concurrent.futures
from contextlib import closing
import io
import json
from pathlib import Path
import tempfile
import threading
import unittest
import proxy


class Limits(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.db=Path(folder.name)/"pilot.sqlite"
        proxy.init(self.db)
        self.sql("INSERT INTO config VALUES (1,1000000,4,1,1,0)")
        for name in ("alice","bob"):
            self.sql("INSERT INTO users VALUES(?,?,1,0)",(name,proxy.digest(name)))
        self.count=0

    def sql(self,query,args=()):
        with closing(proxy.connect(self.db)) as db, db:
            db.execute(query,args)

    def request(self,user,rid,infer=None):
        req={"id":proxy.digest(rid),"request":"整理定价","facts":["已核实三家定价"]}
        return proxy.summarize(self.db,user,req,infer or self.model)

    def model(self,body):
        self.count+=1
        return {"sentence":"三家定价已核实","quotes":["已核实三家定价"],"evidenceIDs":[0]}

    def test_users_and_retries(self):
        self.assertEqual(self.request("alice","a"),self.request("alice","a"))
        with self.assertRaisesRegex(proxy.Problem,"quota"): self.request("alice","b")
        self.request("bob","a")
        self.assertEqual(self.count,2)
        self.sql("UPDATE users SET revoked=1 WHERE name='alice'")
        with self.assertRaisesRegex(proxy.Problem,"revoked"): self.request("alice","a")
        self.sql("UPDATE config SET paused=1")
        with self.assertRaisesRegex(proxy.Problem,"paused"): self.request("bob","a")

    def test_budget_race(self):
        self.request("alice","calibrate")
        with closing(proxy.connect(self.db)) as db:
            one=db.execute("SELECT cost FROM calls").fetchone()[0]
        self.sql("DELETE FROM calls")
        self.sql("UPDATE config SET budget=?",(one,))
        self.count=0
        barrier=threading.Barrier(2)
        def run(user):
            barrier.wait()
            try: self.request(user,"r");return "ok"
            except proxy.Problem as e:return e.code
        with concurrent.futures.ThreadPoolExecutor() as pool:
            self.assertEqual(sorted(pool.map(run,("alice","bob"))),["budget","ok"])
        self.assertEqual(self.count,1)

    def test_busy_and_provider_failure(self):
        self.sql("UPDATE config SET slots=1")
        started,release=threading.Event(),threading.Event()
        def slow(body):
            started.set()
            release.wait(3)
            raise TimeoutError()
        with concurrent.futures.ThreadPoolExecutor() as pool:
            first=pool.submit(self.request,"alice","same",slow)
            self.assertTrue(started.wait(2))
            with self.assertRaisesRegex(proxy.Problem,"running"): self.request("alice","same")
            with self.assertRaisesRegex(proxy.Problem,"busy"): self.request("bob","different")
            release.set()
            with self.assertRaisesRegex(proxy.Problem,"provider_error"):first.result()
        with self.assertRaisesRegex(proxy.Problem,"provider_error"):self.request("alice","same")
        self.assertEqual(self.count,0)

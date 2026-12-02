import unittest
from datetime import datetime
from app.booking.appointment_request_policy import LOCAL_TZ, working_deadline

class WorkingTimeTests(unittest.TestCase):
    def test_examples(self):
        def dt(day,h,m=0): return datetime(2026,12,day,h,m,tzinfo=LOCAL_TZ)
        for start, expected in [(dt(2,7,30),dt(2,9,30)),(dt(2,11),dt(2,14)),(dt(2,12,15),dt(2,15)),(dt(2,16),dt(3,8,30)),(dt(2,22),dt(3,9,30))]:
            self.assertEqual(working_deadline(start,120,dt(5,17)),expected)
        self.assertIsNone(working_deadline(dt(2,22),120,dt(3,7,30)))
        self.assertEqual(working_deadline(dt(2,16),120,dt(2,20)),dt(2,17))
        self.assertEqual(working_deadline(dt(2,16),120,dt(5,17),lambda d:d.day!=3),dt(4,8,30))

if __name__=='__main__': unittest.main()

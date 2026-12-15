"""Local Flask development scheduler; use a dedicated worker in production."""
import os
import sys
import atexit
from werkzeug.serving import is_running_from_reloader
from app.extensions import db


def start_shop_scheduler(app):
    if os.getenv('SHOP_SCHEDULER_ENABLED', 'true').lower() != 'true':
        return
    if os.getenv('FLASK_RUN_FROM_CLI') != 'true' or 'run' not in sys.argv[1:]:
        return
    # In debug mode the parent only watches files. --no-reload is handled too.
    reload_enabled = ('--reload' in sys.argv or (app.debug and '--no-reload' not in sys.argv))
    if reload_enabled and not is_running_from_reloader():
        return
    if 'shop_scheduler' in app.extensions:
        return
    from apscheduler.schedulers.background import BackgroundScheduler
    from app.shop.sepay import expire_unpaid_sepay_orders
    from app.shop.pickup import expire_pickups
    from app.shop.return_processing import process_return_deadlines

    def check():
        with app.app_context():
            try:
                expire_unpaid_sepay_orders()
                expire_pickups()
                process_return_deadlines()
                db.session.commit()
            except Exception:
                db.session.rollback()
                app.logger.exception('Shop deadline check failed')
            finally:
                db.session.remove()

    from datetime import datetime, timezone
    scheduler = BackgroundScheduler(timezone='UTC', daemon=True)
    scheduler.add_job(check, 'interval', seconds=60, id='shop_deadlines',
                      max_instances=1, coalesce=True, next_run_time=datetime.now(timezone.utc))
    scheduler.start()
    app.extensions['shop_scheduler'] = scheduler
    atexit.register(lambda: scheduler.shutdown(wait=False) if scheduler.running else None)
    app.logger.warning('VetMate shop scheduler started (60s)')

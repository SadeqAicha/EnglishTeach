from django.core.management.base import BaseCommand
from django.utils import timezone
from datetime import timedelta


class Command(BaseCommand):
    help = 'Process pending analysis queue entries'

    def handle(self, *args, **options):
        from analysis.models import AnalysisQueue
        from analysis.error_analyzer_client import analyze_submission, AnalyzerUnavailableError
        from django.db import transaction

        self.stdout.write('Processing analysis queue...')

        with transaction.atomic():
            pending = list(
                AnalysisQueue.objects
                .select_for_update(skip_locked=True)
                .filter(status=AnalysisQueue.Status.PENDING, next_retry_at__lte=timezone.now())
                .select_related('submission__student', 'submission__quiz')
                [:10]
            )
            for entry in pending:
                entry.status = AnalysisQueue.Status.PROCESSING
                entry.save(update_fields=['status'])

        for entry in pending:
            try:
                analyze_submission(entry.submission)
                entry.delete()
                self.stdout.write(self.style.SUCCESS(f'  Processed submission {entry.submission_id}'))
            except (AnalyzerUnavailableError, Exception) as e:
                entry.retry_count += 1
                entry.next_retry_at = timezone.now() + timedelta(seconds=60)
                entry.status = AnalysisQueue.Status.PENDING
                entry.save(update_fields=['retry_count', 'next_retry_at', 'status'])
                self.stdout.write(self.style.WARNING(f'  Failed {entry.submission_id}: {e}'))

        self.stdout.write('Done.')

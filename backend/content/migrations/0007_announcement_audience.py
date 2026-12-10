from django.db import migrations, models
import django.db.models.deletion
from django.conf import settings


def _migrate_announcements(apps, schema_editor):
    Announcement = apps.get_model('content', 'Announcement')
    AnnouncementAudience = apps.get_model('content', 'AnnouncementAudience')
    for ann in Announcement.objects.select_related('enrolled_class').all():
        if ann.enrolled_class:
            # Set teacher from the class
            ann.teacher = ann.enrolled_class.teacher
            ann.save(update_fields=['teacher'])
            # Add class to audience
            AnnouncementAudience.objects.get_or_create(
                announcement=ann,
                **{'class_id': ann.enrolled_class_id}
            )


class Migration(migrations.Migration):

    dependencies = [
        ('content', '0006_lesson_audience_all'),
        ('classes', '0001_initial'),
    ]

    operations = [
        # Add new fields
        migrations.AddField(
            model_name='announcement',
            name='title',
            field=models.CharField(max_length=200, blank=True, default=''),
        ),
        migrations.AddField(
            model_name='announcement',
            name='audience_all',
            field=models.BooleanField(default=False),
        ),
        migrations.AlterField(
            model_name='announcement',
            name='teacher',
            field=models.ForeignKey(
                to=settings.AUTH_USER_MODEL,
                on_delete=django.db.models.deletion.CASCADE,
                related_name='announcements_new',
                null=True,
            ),
        ),
        # Create the M2M through table
        migrations.CreateModel(
            name='AnnouncementAudience',
            fields=[
                ('id', models.AutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('announcement', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, to='content.announcement')),
                ('class', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, to='classes.class', db_column='class_id')),
            ],
            options={'db_table': 'announcement_audience'},
        ),
        migrations.AddField(
            model_name='announcement',
            name='audience',
            field=models.ManyToManyField(
                blank=True,
                related_name='audience_announcements',
                through='content.AnnouncementAudience',
                to='classes.class',
            ),
        ),
        # Data migration: copy enrolled_class → teacher and audience
        migrations.RunPython(
            _migrate_announcements,
            migrations.RunPython.noop,
        ),
        # Remove old FK
        migrations.RemoveField(model_name='announcement', name='enrolled_class'),
        # Make teacher non-null now that data is migrated
        migrations.AlterField(
            model_name='announcement',
            name='teacher',
            field=models.ForeignKey(
                to=settings.AUTH_USER_MODEL,
                on_delete=django.db.models.deletion.CASCADE,
                related_name='announcements',
            ),
        ),
    ]

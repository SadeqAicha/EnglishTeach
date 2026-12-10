from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('classes', '0001_initial'),
        ('content', '0007_announcement_audience'),
    ]

    operations = [
        # Can't ALTER a M2M — remove the through= version and recreate directly
        migrations.RemoveField(
            model_name='announcement',
            name='audience',
        ),
        migrations.DeleteModel(
            name='AnnouncementAudience',
        ),
        migrations.AddField(
            model_name='announcement',
            name='audience',
            field=models.ManyToManyField(
                blank=True,
                related_name='audience_announcements',
                to='classes.class',
            ),
        ),
    ]

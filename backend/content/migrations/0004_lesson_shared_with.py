from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('content', '0003_announcement_published'),
        ('classes', '0001_initial'),
    ]

    operations = [
        migrations.AddField(
            model_name='lesson',
            name='shared_with',
            field=models.ManyToManyField(
                blank=True,
                related_name='shared_lessons',
                to='classes.class',
            ),
        ),
    ]

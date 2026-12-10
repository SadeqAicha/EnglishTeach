from django.db import migrations, models


def copy_lesson_audience(apps, schema_editor):
    vendor = schema_editor.connection.vendor
    conflict = "OR IGNORE " if vendor == "sqlite" else ""
    suffix = "" if vendor == "sqlite" else " ON CONFLICT DO NOTHING"
    with schema_editor.connection.cursor() as cursor:
        cursor.execute(f"""
            INSERT {conflict}INTO lesson_audience (lesson_id, class_id)
            SELECT id, class_id FROM lesson
            WHERE class_id IS NOT NULL{suffix};
        """)
        cursor.execute(f"""
            INSERT {conflict}INTO lesson_audience (lesson_id, class_id)
            SELECT lesson_id, class_id FROM lesson_shared_with{suffix};
        """)


class Migration(migrations.Migration):

    dependencies = [
        ('content', '0004_lesson_shared_with'),
        ('classes', '0001_initial'),
    ]

    operations = [
        # 1. Add audience M2M (creates the join table)
        migrations.AddField(
            model_name='lesson',
            name='audience',
            field=models.ManyToManyField(
                blank=True,
                related_name='audience_lessons',
                to='classes.class',
            ),
        ),
        # 2. Migrate data: enrolled_class + shared_with → audience
        migrations.RunPython(copy_lesson_audience, migrations.RunPython.noop),
        # 3. Remove shared_with
        migrations.RemoveField(model_name='lesson', name='shared_with'),
        # 4. Remove enrolled_class FK
        migrations.RemoveField(model_name='lesson', name='enrolled_class'),
    ]

{#
    SCD2 snapshot of the 18 ship classes.

    Ship classes (sloop, frigate, galleon, ...) have not changed in centuries.
    This snapshot tracks slowly-changing history on data that does not slowly
    change. Every downstream consumer now has to remember to filter
    `dbt_valid_to is null` or they double-count.
#}
{% snapshot class_snapshot %}
    {{
        config(
            target_schema='snapshots',
            unique_key='id',
            strategy='check',
            check_cols='all'
        )
    }}
    select id, name from {{ source('raw', 'ship_classes') }}
{% endsnapshot %}

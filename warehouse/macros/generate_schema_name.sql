{#
    Use the custom schema name verbatim, so our schemas are just `gold`,
    `analytics`, `reporting`, etc. rather than dbt's default
    `<target_schema>_<custom>` form.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}

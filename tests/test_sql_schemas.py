"""Check the installation scripts against the SQLite DDL shipped in the plugins."""
from pathlib import Path
import re
import sqlite3
import unittest

SM = Path(__file__).resolve().parents[1] / 'addons/sourcemod'
SCHEMAS = SM / 'configs/sql-init-callvote'
TABLES = {
    'callvote_bans': 'callvote_bans/db.sp',
    'callvote_kicklimit': 'callvote_kicklimit.sp',
    'callvote_log': 'callvote_log/storage.sp',
}


def schema(engine, table):
    return (SCHEMAS / engine / f'{table}.sql').read_text()


def sqlite_bootstrap(source, table):
    # Bans and SQL assemble CREATE TABLE in fragments, KickLimit uses one string.
    start = source.index('"CREATE TABLE IF NOT EXISTS')
    end = source.index('"CREATE INDEX', start)
    fragments = re.findall(r'"([^"]*)"', source[start:end])
    ddl = ''
    for fragment in fragments:
        ddl += fragment
        if ddl.rstrip('; ').endswith(')') and not fragment.endswith(', '):
            break
    yield ddl % table
    for index in re.findall(r'"(CREATE INDEX IF NOT EXISTS [^"]+)"', source[end:]):
        yield index % table


def sqlite_layout(db, table):
    columns = db.execute(f'PRAGMA table_info({table})').fetchall()
    indexes = {name: (unique, db.execute(f'PRAGMA index_info({name})').fetchall())
               for _, name, unique, *_ in db.execute(f'PRAGMA index_list({table})')}
    return columns, indexes


class DatabaseSchemas(unittest.TestCase):
    def test_installer_matches_sqlite_bootstrap(self):
        for table, path in TABLES.items():
            with self.subTest(table=table):
                source = (SM / 'scripting' / path).read_text()
                runtime = sqlite3.connect(':memory:')
                installed = sqlite3.connect(':memory:')
                self.addCleanup(runtime.close)
                self.addCleanup(installed.close)
                for statement in sqlite_bootstrap(source, table):
                    runtime.execute(statement)
                installed.executescript(schema('sqlite', table))
                expected = sqlite_layout(runtime, table)
                self.assertTrue(expected[0] and expected[1])
                self.assertEqual(expected, sqlite_layout(installed, table))
                # Existing data must survive running the installer again.
                installed.execute(f'INSERT INTO {table} (id, account_id, ban_type, created_timestamp) VALUES (1, 42, 4, 90)'
                                  if table == 'callvote_bans' else f'INSERT INTO {table} (id) VALUES (1)')
                installed.executescript(schema('sqlite', table))
                self.assertEqual([(1,)], installed.execute(f'SELECT id FROM {table}').fetchall())
                self.assertEqual(expected, sqlite_layout(installed, table))

    def test_remote_columns_match(self):
        for table in TABLES:
            with self.subTest(table=table):
                mysql = schema('mysql', table).replace('`', '')
                pgsql = schema('pgsql', table)
                for ddl in (mysql, pgsql):
                    self.assertIn(f'CREATE TABLE IF NOT EXISTS {table} (', ddl)
                self.assertIn('id BIGSERIAL PRIMARY KEY', pgsql)
                self.assertNotIn('`', pgsql)
                columns = r'^    ([a-z_0-9]+) [A-Z]'
                self.assertEqual(re.findall(columns, mysql, re.M), re.findall(columns, pgsql, re.M))
                self.assertEqual(mysql.count('    KEY '), pgsql.count('CREATE INDEX IF NOT EXISTS '))

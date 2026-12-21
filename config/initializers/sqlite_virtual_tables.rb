module SqliteVirtualTables
  def virtual_tables
    query = "SELECT name, sql FROM sqlite_master WHERE sql LIKE 'CREATE VIRTUAL %'"
    exec_query(query, "SCHEMA").cast_values.map do |table_name, sql|
      _, module_name, arguments = sql.match(/USING\s+(\w+)\s*\((.*)\)/im).to_a
      [ table_name, [ module_name, arguments ] ]
    end
  end
end

ActiveSupport.on_load(:active_record) do
  ActiveRecord::ConnectionAdapters::SQLite3Adapter.prepend(SqliteVirtualTables)
end

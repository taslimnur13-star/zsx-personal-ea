//+------------------------------------------------------------------+
//|                                                     ZSX_Json.mqh |
//|           Lightweight Zero-Dependency JSON Helpers for MQL5      |
//+------------------------------------------------------------------+
#ifndef __ZSX_JSON_MQH__
#define __ZSX_JSON_MQH__

// Escape string untuk JSON output
string ZSX_JsonEscape(const string s)
{
   string out = s;
   StringReplace(out, "\\", "\\\\");
   StringReplace(out, "\"", "\\\"");
   StringReplace(out, "\n", "\\n");
   StringReplace(out, "\r", "\\r");
   StringReplace(out, "\t", "\\t");
   return out;
}

// Ambil sub-objek JSON berdasarkan key, misal "grid": { ... }
string ZSX_JsonGetObject(const string json, const string key)
{
   string pattern = "\"" + key + "\"";
   int pos = StringFind(json, pattern);
   if(pos < 0) return "";

   int colon = StringFind(json, ":", pos + StringLen(pattern));
   if(colon < 0) return "";

   int len = StringLen(json);
   int start = colon + 1;
   while(start < len)
   {
      ushort c = StringGetCharacter(json, start);
      if(c == ' ' || c == '\t' || c == '\r' || c == '\n') start++;
      else break;
   }
   if(start >= len || StringGetCharacter(json, start) != '{') return "";
   int depth = 0;
   bool inStr = false;
   for(int i = start; i < len; i++)
   {
      ushort ch = StringGetCharacter(json, i);
      if(ch == '"' && (i == 0 || StringGetCharacter(json, i - 1) != '\\'))
         inStr = !inStr;
      if(inStr) continue;

      if(ch == '{') depth++;
      else if(ch == '}')
      {
         depth--;
         if(depth == 0)
            return StringSubstr(json, start, i - start + 1);
      }
   }
   return "";
}

// Cari posisi awal value setelah "key":
int ZSX_JsonFindValueStart(const string json, const string key)
{
   string pattern = "\"" + key + "\"";
   int searchFrom = 0;
   int len = StringLen(json);

   while(searchFrom < len)
   {
      int pos = StringFind(json, pattern, searchFrom);
      if(pos < 0) return -1;

      int afterKey = pos + StringLen(pattern);
      while(afterKey < len)
      {
         ushort c = StringGetCharacter(json, afterKey);
         if(c == ' ' || c == '\t' || c == '\r' || c == '\n') afterKey++;
         else break;
      }

      if(afterKey < len && StringGetCharacter(json, afterKey) == ':')
      {
         int valStart = afterKey + 1;
         while(valStart < len)
         {
            ushort c = StringGetCharacter(json, valStart);
            if(c == ' ' || c == '\t' || c == '\r' || c == '\n') valStart++;
            else break;
         }
         return valStart;
      }

      searchFrom = pos + 1;
   }
   return -1;
}

string ZSX_JsonGetString(const string json, const string key, const string defVal = "")
{
   int start = ZSX_JsonFindValueStart(json, key);
   if(start < 0) return defVal;

   int len = StringLen(json);
   if(start >= len || StringGetCharacter(json, start) != '"') return defVal;

   int i = start + 1;
   string res = "";
   while(i < len)
   {
      ushort ch = StringGetCharacter(json, i);
      if(ch == '\\' && i + 1 < len)
      {
         ushort next = StringGetCharacter(json, i + 1);
         if(next == '"')       res += "\"";
         else if(next == '\\') res += "\\";
         else if(next == 'n')  res += "\n";
         else if(next == 'r')  res += "\r";
         else if(next == 't')  res += "\t";
         else                  res += ShortToString(next);
         i += 2;
         continue;
      }
      if(ch == '"') return res;
      res += ShortToString(ch);
      i++;
   }
   return defVal;
}

double ZSX_JsonGetDouble(const string json, const string key, const double defVal = 0.0)
{
   int start = ZSX_JsonFindValueStart(json, key);
   if(start < 0) return defVal;

   int len = StringLen(json);
   int end = start;
   while(end < len)
   {
      ushort ch = StringGetCharacter(json, end);
      if((ch >= '0' && ch <= '9') || ch == '-' || ch == '+' || ch == '.' || ch == 'e' || ch == 'E')
         end++;
      else
         break;
   }
   if(end == start) return defVal;
   return StringToDouble(StringSubstr(json, start, end - start));
}

long ZSX_JsonGetLong(const string json, const string key, const long defVal = 0)
{
   int start = ZSX_JsonFindValueStart(json, key);
   if(start < 0) return defVal;

   int len = StringLen(json);
   int end = start;
   while(end < len)
   {
      ushort ch = StringGetCharacter(json, end);
      if((ch >= '0' && ch <= '9') || ch == '-' || ch == '+')
         end++;
      else
         break;
   }
   if(end == start) return defVal;
   return StringToInteger(StringSubstr(json, start, end - start));
}

int ZSX_JsonGetInt(const string json, const string key, const int defVal = 0)
{
   return (int)ZSX_JsonGetLong(json, key, (long)defVal);
}

bool ZSX_JsonGetBool(const string json, const string key, const bool defVal = false)
{
   int start = ZSX_JsonFindValueStart(json, key);
   if(start < 0) return defVal;

   if(StringSubstr(json, start, 4) == "true")  return true;
   if(StringSubstr(json, start, 5) == "false") return false;
   return defVal;
}

#endif
